#[cfg(target_os = "linux")]
mod wayland;
#[cfg(target_os = "linux")]
mod x11;

#[cfg(target_os = "linux")]
fn main() -> avesd_desktop::Result<()> {
    if std::env::var_os("DISPLAY").is_some_and(|value| !value.is_empty()) {
        avesd_desktop::run(x11::show)
    } else {
        avesd_desktop::run(wayland::show)
    }
}

#[cfg(not(target_os = "linux"))]
fn main() -> std::process::ExitCode {
    eprintln!("avesd-linux requires Linux");
    std::process::ExitCode::FAILURE
}
