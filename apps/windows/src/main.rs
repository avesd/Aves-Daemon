#[cfg(windows)]
mod win32;

#[cfg(windows)]
fn main() -> avesd_desktop::Result<()> {
    win32::run()
}

#[cfg(not(windows))]
fn main() -> std::process::ExitCode {
    eprintln!("avesd-windows requires Windows");
    std::process::ExitCode::FAILURE
}
