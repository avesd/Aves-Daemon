#[unsafe(no_mangle)]
pub extern "C" fn avesd_next_click_count(current: u64) -> u64 {
    avesd_core::next_click_count(current)
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_region_cell(latitude: f64, longitude: f64) -> u64 {
    avesd_core::region::cell(latitude, longitude).unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_region_is_valid(cell: u64) -> bool {
    avesd_core::region::is_region(cell)
}

mod overlay;

#[cfg(test)]
mod tests {
    use super::overlay::avesd_event_is_playable;
    use std::{collections::BTreeSet, env, ffi::OsString, fs, path::Path};

    fn json_names(dir: &Path) -> BTreeSet<OsString> {
        fs::read_dir(dir)
            .unwrap_or_else(|error| panic!("{}: {error}", dir.display()))
            .map(|entry| entry.unwrap().file_name())
            .filter(|name| Path::new(name).extension().is_some_and(|ext| ext == "json"))
            .collect()
    }

    #[test]
    fn public_event_samples() {
        let bundled = Path::new(env!("CARGO_MANIFEST_DIR")).join("../avesd-events/fixtures/public");
        let names = json_names(&bundled);
        assert!(!names.is_empty(), "the public event snapshot is empty");
        let source = env::var_os("MURMUR_EVENT_FIXTURES");
        if let Some(dir) = source.as_deref() {
            assert_eq!(
                names,
                json_names(Path::new(dir)),
                "public event sample filenames differ"
            );
        }
        for name in names {
            let path = bundled.join(&name);
            let bytes = fs::read(&path).unwrap();
            if let Some(dir) = source.as_deref() {
                assert!(
                    bytes == fs::read(Path::new(dir).join(&name)).unwrap(),
                    "{} differs from the service fixture",
                    path.display()
                );
            }
            assert!(
                unsafe { avesd_event_is_playable(bytes.as_ptr(), bytes.len()) },
                "{} is unplayable through the desktop FFI",
                path.display()
            );
        }
    }
}
