use crate::{Cli, monitor::ProcessMonitor};
use std::{fs::{self,File}, io::{Write,BufWriter}, process::{Command,Stdio}, time::{Duration,Instant}};
use serde_json::json;
use sysinfo::System;
pub struct Benchmark;
impl Benchmark {
    pub fn run(cli: Cli) -> Result<i32, Box<dyn std::error::Error>> {
        fs::create_dir_all(&cli.output)?;
        let out = &cli.output;
        let mut resources = BufWriter::new(File::create(out.join("resources.tsv"))?);
        let mut processes = BufWriter::new(File::create(out.join("processes.tsv"))?);
        writeln!(resources,"elapsed_s\tprocesses\trss_bytes\tvirtual_bytes\tpss_bytes\tuss_bytes\tswap_bytes\tcpu_percent\tsystem_total_bytes\tsystem_available_bytes\tsystem_used_bytes\tsystem_swap_used_bytes")?;
        writeln!(processes,"elapsed_s\tpid\tparent\trss_bytes\tvirtual_bytes\tcpu_percent\tread_bytes\twritten_bytes\tpss_bytes\tuss_bytes\tswap_bytes")?;
        fs::write(out.join("command.json"),serde_json::to_vec_pretty(&cli.command.iter().map(|s|s.to_string_lossy()).collect::<Vec<_>>())?)?;
        let system = System::new_all();
        fs::write(out.join("system.json"),serde_json::to_vec_pretty(&json!({"os":System::long_os_version(),"kernel":System::kernel_version(),"arch":std::env::consts::ARCH,"logical_cpus":system.cpus().len(),"cpu":system.cpus().first().map(|c|c.brand()),"total_memory_bytes":system.total_memory(),"runner_version":env!("CARGO_PKG_VERSION"),"interval_ms":cli.interval_ms}))?)?;
        drop(system);
        let stdout = File::create(out.join("stdout.log"))?;
        let stderr = File::create(out.join("stderr.log"))?;
        let start = Instant::now();
        let mut child = Command::new(&cli.command[0]).args(&cli.command[1..]).stdin(Stdio::null()).stdout(stdout).stderr(stderr).spawn()?;
        let result = (|| -> Result<_,Box<dyn std::error::Error>> {
            let mut monitor = ProcessMonitor::new(child.id());
            let interval = Duration::from_millis(cli.interval_ms);
            let mut peak_rss = None::<u64>;
            let mut peak_pss = None::<u64>;
            let mut samples = 0u64;
            let mut previous = None::<(f64,u64)>;
            let mut rss_byte_seconds = 0.0;
            let status = 'sampling: loop {
                if let Some(status) = child.try_wait()? { break status; }
                let (s,rows) = monitor.sample(start.elapsed().as_secs_f64());
                if !rows.is_empty() {
                    samples += 1;
                    peak_rss = Some(peak_rss.unwrap_or(0).max(s.rss_bytes));
                    if let Some(p) = s.pss_bytes { peak_pss = Some(peak_pss.unwrap_or(0).max(p)); }
                    if let Some((t,r)) = previous { rss_byte_seconds += (s.elapsed_s-t)*(r as f64+s.rss_bytes as f64)/2.0; }
                    previous = Some((s.elapsed_s,s.rss_bytes));
                }
                writeln!(resources,"{:.6}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",s.elapsed_s,s.processes,s.rss_bytes,s.virtual_bytes,Self::optional(s.pss_bytes),Self::optional(s.uss_bytes),Self::optional(s.swap_bytes),s.cpu_percent,s.system_total_bytes,s.system_available_bytes,s.system_used_bytes,s.system_swap_used_bytes)?;
                for p in rows { writeln!(processes,"{:.6}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",s.elapsed_s,p.pid,p.parent.map(|x|x.to_string()).unwrap_or_default(),p.rss_bytes,p.virtual_bytes,p.cpu_percent,p.read_bytes,p.written_bytes,Self::optional(p.pss_bytes),Self::optional(p.uss_bytes),Self::optional(p.swap_bytes))?; }
                resources.flush()?; processes.flush()?;
                // Poll exit frequently without increasing resource sampling frequency.
                let deadline = Instant::now()+interval;
                loop { if let Some(status)=child.try_wait()? { break 'sampling status; } let left=deadline.saturating_duration_since(Instant::now()); if left.is_zero(){break;} std::thread::sleep(left.min(Duration::from_millis(5))); }
            };
            let elapsed = start.elapsed().as_secs_f64();
            let code = status.code().unwrap_or(1);
            fs::write(out.join("summary.json"),serde_json::to_vec_pretty(&json!({"elapsed_seconds":elapsed,"exit_code":status.code(),"success":status.success(),"samples":samples,"sampled_peak_rss_bytes":peak_rss,"sampled_peak_pss_bytes":peak_pss,"sampled_rss_byte_seconds":rss_byte_seconds,"integration_scope":"between nonempty samples only"}))?)?;
            Ok(code)
        })();
        if result.is_err() { let _=child.kill(); let _=child.wait(); }
        result
    }
    fn optional(v: Option<u64>) -> String { v.map(|x|x.to_string()).unwrap_or_default() }
}
