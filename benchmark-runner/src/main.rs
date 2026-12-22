mod monitor;
mod benchmark;
use clap::Parser;
use std::{ffi::OsString, path::PathBuf};
#[derive(Parser)]
#[command(version, about = "Sample application process-tree resources")]
pub struct Cli {
    #[arg(long, default_value_t = 100, value_parser = clap::value_parser!(u64).range(1..))]
    interval_ms: u64,
    #[arg(long)]
    output: PathBuf,
    #[arg(last = true, required = true, num_args = 1..)]
    command: Vec<OsString>,
}
fn main() -> std::process::ExitCode {
    match benchmark::Benchmark::run(Cli::parse()) {
        Ok(status) => std::process::ExitCode::from(status.clamp(0,255) as u8),
        Err(e) => { eprintln!("benchmark-runner: {e}"); std::process::ExitCode::FAILURE }
    }
}
