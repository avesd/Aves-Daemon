use crate::{Result, TransientDisplayError};
use avesd_core::overlay::content::Content;
use avesd_events::Event;
use chrono::NaiveDateTime;
use std::{
    env, fs,
    io::{ErrorKind, Read, Write},
    path::PathBuf,
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use ureq::Agent;

const MAX_BODY: u64 = 64 * 1024;
const HISTORY_SECONDS: i64 = 3 * 60 * 60;

// Newest first, shared across regions of the official service.
pub(crate) struct History {
    path: PathBuf,
    played: Vec<(String, i64)>,
    _lock: fs::File,
}

impl History {
    pub(crate) fn open(path: PathBuf) -> Result<Self> {
        // Keep a separate lock file because saving replaces the history file.
        let lock = fs::File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(path.with_extension("lock"))?;
        match lock.try_lock() {
            Ok(()) => {}
            Err(fs::TryLockError::WouldBlock) => {
                return Err("Aves Daemon is already polling for this user".into());
            }
            Err(fs::TryLockError::Error(e)) => return Err(e.into()),
        }
        let played = match fs::read(&path) {
            Ok(bytes) => serde_json::from_slice(&bytes)
                .map_err(|e| format!("Invalid playback history at {}: {e}", path.display()))?,
            Err(e) if e.kind() == ErrorKind::NotFound => Vec::new(),
            Err(e) => {
                return Err(
                    format!("Cannot read playback history at {}: {e}", path.display()).into(),
                );
            }
        };
        Ok(Self {
            path,
            played,
            _lock: lock,
        })
    }

    fn save(&self) -> Result<()> {
        let mut temp = tempfile::NamedTempFile::new_in(self.path.parent().unwrap())?;
        temp.write_all(&serde_json::to_vec(&self.played)?)?;
        temp.persist(&self.path)?;
        Ok(())
    }

    pub(crate) fn record(&mut self, id: &str) -> Result<()> {
        self.played.insert(0, (id.to_owned(), now()));
        self.save()
    }

    fn present(
        &mut self,
        event: &Event,
        show: impl FnOnce(&Event, &mut History) -> Result<()>,
    ) -> Result<bool> {
        if self.played.iter().any(|(id, _)| id == &event.id) {
            return Ok(false);
        }
        let before = self.played.len();
        match show(event, self) {
            Err(error) if error.is::<TransientDisplayError>() => {
                eprintln!("Playback interrupted ({error})")
            }
            result => result?,
        }
        // The host can fail or close either side of the first visible frame.
        Ok(self.played.len() != before)
    }
}

pub(crate) fn poll(
    cell: u64,
    mut show: impl FnMut(&Event, &mut History) -> Result<()>,
) -> Result<()> {
    let mut history = History::open(history_path()?)?;
    let agent: Agent = Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(30)))
        .max_redirects(0)
        .http_status_as_error(false)
        .build()
        .into();
    let url = format!("https://murmur-api.avesd.ai/v1/regions/{cell:x}/event");
    let mut minutes = 0;
    loop {
        let before = history.played.len();
        let time = now();
        history
            .played
            .retain(|(_, at)| *at > time - HISTORY_SECONDS && *at <= time);
        let (event, retry) = fetch(&agent, &url, &history.played).unwrap_or_else(|error| {
            eprintln!("Murmur poll failed ({error})");
            (None, 0)
        });
        let shown = match event {
            Some(event) => history.present(&event, &mut show)?,
            None => false,
        };
        if !shown && before != history.played.len() {
            history.save()?;
        }
        minutes = if shown { (minutes + 5).min(15) } else { 5 };
        thread::sleep(Duration::from_secs(retry.max(minutes * 60)));
    }
}

fn history_path() -> Result<PathBuf> {
    let root = if cfg!(windows) {
        env::var_os("LOCALAPPDATA").map(PathBuf::from)
    } else {
        env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
            .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/state")))
    };
    let dir = root
        .ok_or("Cannot locate the user state directory")?
        .join("avesd");
    fs::create_dir_all(&dir)?;
    Ok(dir.join("played.json"))
}

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as i64
}

fn fetch(agent: &Agent, url: &str, played: &[(String, i64)]) -> Result<(Option<Event>, u64)> {
    let ids = played
        .iter()
        .filter(|(id, _)| id.len() <= 256)
        .take(64)
        .map(|(id, _)| ("played", id));
    let mut response = agent.get(url).query_pairs(ids).call()?;
    match response.status().as_u16() {
        200 => Ok((Some(decode(response.body_mut().as_reader())?), 0)),
        204 => Ok((None, 0)),
        429 | 503 => {
            let delay = response
                .headers()
                .get("retry-after")
                .and_then(|header| header.to_str().ok())
                .map_or(0, |s| retry_after(s, now()));
            Ok((None, delay))
        }
        status => Err(format!("HTTP {status}").into()),
    }
}

fn decode(body: impl Read) -> Result<Event> {
    // Limit decoded bytes too when the transport decompresses the body.
    let mut bytes = Vec::new();
    body.take(MAX_BODY + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 > MAX_BODY {
        return Err("Murmur event exceeds 64 KiB".into());
    }
    let event: Event = serde_json::from_slice(&bytes).map_err(|_| "Invalid Murmur event JSON")?;
    if Content::new(&event).is_none() {
        return Err("Invalid Murmur event".into());
    }
    Ok(event)
}

fn retry_after(header: &str, now: i64) -> u64 {
    let value = header.trim();
    if !value.is_empty() && value.bytes().all(|b| b.is_ascii_digit()) {
        return value.parse::<u32>().unwrap_or(u32::MAX).into();
    }
    [
        "%a, %d %b %Y %H:%M:%S GMT",
        "%A, %d-%b-%y %H:%M:%S GMT",
        "%a %b %e %H:%M:%S %Y",
    ]
    .iter()
    .find_map(|fmt| NaiveDateTime::parse_from_str(value, fmt).ok())
    .map_or(0, |at| {
        (at.and_utc().timestamp() - now).clamp(0, i64::from(u32::MAX)) as u64
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOTE: &[u8] = include_bytes!("../../../crates/avesd-events/fixtures/note.json");

    #[test]
    fn transient_failures_preserve_the_first_visible_frame_and_allow_another_poll() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("played.json");
        let note = decode(NOTE).unwrap();
        let mut live = History::open(path.clone()).unwrap();
        let timeout = || Err(TransientDisplayError("timeout").into());
        assert!(!live.present(&note, |_, _| timeout()).unwrap());
        assert!(!path.exists());
        assert!(
            live.present(&note, |event, history| {
                history.record(&event.id)?;
                timeout()
            })
            .unwrap()
        );
        assert!(
            !live
                .present(&note, |_, _| panic!("replayed event"))
                .unwrap()
        );
        let mut other = note;
        other.id.push('2');
        assert!(
            live.present(&other, |_, _| Err("unsupported compositor".into()))
                .is_err()
        );
    }

    #[test]
    fn damaged_history_blocks_polling_without_overwriting_the_file() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("played.json");
        let partial = br#"[["one",123]"#;
        fs::write(&path, partial).unwrap();
        assert!(
            matches!(History::open(path.clone()), Err(e) if e.to_string().contains("played.json"))
        );
        assert_eq!(fs::read(&path).unwrap(), partial);
    }

    #[test]
    fn only_one_live_session_can_own_a_history_file() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("played.json");
        let mut first = History::open(path.clone()).unwrap();
        assert!(
            matches!(History::open(path.clone()), Err(e) if e.to_string().contains("already polling"))
        );
        let note = decode(NOTE).unwrap();
        first.record(&note.id).unwrap();
        drop(first);
        let mut next = History::open(path.clone()).unwrap();
        assert!(
            !next
                .present(&note, |_, _| panic!("replayed event after restart"))
                .unwrap()
        );
        next.record("two").unwrap();
        drop(next);
        let saved = History::open(path).unwrap();
        assert_eq!(saved.played[0].0, "two");
        assert_eq!(saved.played[1].0, note.id);
    }

    #[test]
    fn polling_requires_a_nonblank_id_and_playable_content() {
        let mut note: serde_json::Value = serde_json::from_slice(NOTE).unwrap();
        for id in ["", " \t\n"] {
            note["id"] = id.into();
            assert!(decode(serde_json::to_vec(&note).unwrap().as_slice()).is_err());
        }
        for id in ["demo", " demo "] {
            note["id"] = id.into();
            assert_eq!(
                decode(serde_json::to_vec(&note).unwrap().as_slice())
                    .unwrap()
                    .id,
                id
            );
        }
        note["data"]["summary"] = "".into();
        assert!(decode(serde_json::to_vec(&note).unwrap().as_slice()).is_err());
    }

    #[test]
    fn rejects_oversized_but_otherwise_valid_json() {
        let mut bytes = NOTE.to_vec();
        bytes.resize(MAX_BODY as usize + 1, b' ');
        assert!(decode(bytes.as_slice()).is_err());
    }

    #[test]
    fn retry_header_handles_dates_and_oversized_delays() {
        let now = 784111777;
        let http_date = "Sun, 06 Nov 1994 08:49:37 GMT";
        assert_eq!(retry_after(http_date, now), 0);
        assert_eq!(retry_after(http_date, now - 900), 900);
        assert_eq!(
            retry_after("Sunday, 06-Nov-94 08:49:37 GMT", now - 900),
            900
        );
        assert_eq!(retry_after("Sun Nov  6 08:49:37 1994", now - 900), 900);
        assert_eq!(
            retry_after("9999999999999999999999", now),
            u64::from(u32::MAX)
        );
    }
}
