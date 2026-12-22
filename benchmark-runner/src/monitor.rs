use std::collections::{HashMap, HashSet};
use sysinfo::{Pid, ProcessesToUpdate, System};
use serde::Serialize;
#[derive(Debug, Serialize)]
pub struct ProcessSample {
    pub pid: u32,
    pub parent: Option<u32>,
    pub rss_bytes: u64,
    pub virtual_bytes: u64,
    pub cpu_percent: f32,
    pub read_bytes: u64,
    pub written_bytes: u64,
    pub pss_bytes: Option<u64>,
    pub uss_bytes: Option<u64>,
    pub swap_bytes: Option<u64>,
}
impl ProcessSample {
    #[cfg(target_os = "linux")]
    fn private_memory(pid: u32) -> (Option<u64>, Option<u64>, Option<u64>) {
        let Ok(text) = std::fs::read_to_string(format!("/proc/{pid}/smaps_rollup")) else { return (None,None,None) };
        let values: HashMap<_,_> = text.lines().filter_map(|line| {
            let (key, value) = line.split_once(':')?;
            Some((key, value.split_whitespace().next()?.parse::<u64>().ok()?.saturating_mul(1024)))
        }).collect();
        (values.get("Pss").copied(), values.get("Private_Clean").zip(values.get("Private_Dirty")).map(|(a,b)| a+b), values.get("Swap").copied())
    }
    #[cfg(not(target_os = "linux"))]
    fn private_memory(_: u32) -> (Option<u64>, Option<u64>, Option<u64>) { (None,None,None) }
}
#[derive(Serialize)]
pub struct ResourceSample {
    pub elapsed_s: f64,
    pub processes: usize,
    pub rss_bytes: u64,
    pub virtual_bytes: u64,
    pub pss_bytes: Option<u64>,
    pub uss_bytes: Option<u64>,
    pub swap_bytes: Option<u64>,
    pub cpu_percent: f32,
    pub system_total_bytes: u64,
    pub system_available_bytes: u64,
    pub system_used_bytes: u64,
    pub system_swap_used_bytes: u64,
}
impl ResourceSample {
    fn complete_sum(rows: &[ProcessSample], f: impl Fn(&ProcessSample)->Option<u64>) -> Option<u64> {
        rows.iter().map(f).sum()
    }
    pub fn from_rows(elapsed_s: f64, rows: &[ProcessSample], system: &System) -> Self {
        Self { elapsed_s, processes: rows.len(), rss_bytes: rows.iter().map(|p|p.rss_bytes).sum(), virtual_bytes: rows.iter().map(|p|p.virtual_bytes).sum(), pss_bytes: Self::complete_sum(rows, |p|p.pss_bytes), uss_bytes: Self::complete_sum(rows, |p|p.uss_bytes), swap_bytes: Self::complete_sum(rows, |p|p.swap_bytes), cpu_percent: rows.iter().map(|p|p.cpu_percent).sum(), system_total_bytes: system.total_memory(), system_available_bytes: system.available_memory(), system_used_bytes: system.used_memory(), system_swap_used_bytes: system.used_swap() }
    }
}
pub struct ProcessMonitor { system: System, known: HashMap<Pid,u64>, root: Pid }
impl ProcessMonitor {
    pub fn new(root: u32) -> Self { Self { system: System::new(), known: HashMap::new(), root: Pid::from_u32(root) } }
    pub fn sample(&mut self, elapsed: f64) -> (ResourceSample, Vec<ProcessSample>) {
        self.system.refresh_processes(ProcessesToUpdate::All, true);
        self.system.refresh_memory();
        let all = self.system.processes();
        let mut selected: HashSet<Pid> = self.known.iter().filter_map(|(pid,start)| all.get(pid).filter(|p|p.start_time()==*start).map(|_|*pid)).collect();
        if self.known.is_empty() && all.contains_key(&self.root) { selected.insert(self.root); }
        loop {
            let before = selected.len();
            for (pid,p) in all { if p.parent().is_some_and(|parent|selected.contains(&parent)) { selected.insert(*pid); } }
            if selected.len()==before { break; }
        }
        let mut rows = Vec::new();
        for pid in selected {
            let p = &all[&pid];
            self.known.insert(pid,p.start_time());
            let (pss,uss,swap) = ProcessSample::private_memory(pid.as_u32());
            let io = p.disk_usage();
            rows.push(ProcessSample { pid: pid.as_u32(), parent: p.parent().map(|x|x.as_u32()), rss_bytes:p.memory(), virtual_bytes:p.virtual_memory(), cpu_percent:p.cpu_usage(), read_bytes:io.total_read_bytes, written_bytes:io.total_written_bytes, pss_bytes:pss, uss_bytes:uss, swap_bytes:swap });
        }
        rows.sort_by_key(|p|p.pid);
        (ResourceSample::from_rows(elapsed,&rows,&self.system),rows)
    }
}
