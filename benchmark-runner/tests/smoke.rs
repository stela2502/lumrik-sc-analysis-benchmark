#[test]
fn records_exit_and_logs() {
    let out = std::env::temp_dir().join(format!("benchmark-runner-test-{}",std::process::id()));
    let mut cmd = std::process::Command::new(env!("CARGO_BIN_EXE_benchmark-runner"));
    cmd.arg("--output").arg(&out).args(["--interval-ms","20","--"]);
    #[cfg(windows)]
    cmd.args(["cmd.exe","/C","echo hello & exit /b 7"]);
    #[cfg(not(windows))]
    cmd.args(["sh","-c","echo hello; sleep 0.2; exit 7"]);
    assert_eq!(cmd.status().unwrap().code(),Some(7));
    assert!(std::fs::read_to_string(out.join("stdout.log")).unwrap().contains("hello"));
    let summary: serde_json::Value=serde_json::from_str(&std::fs::read_to_string(out.join("summary.json")).unwrap()).unwrap();
    assert_eq!(summary["exit_code"].as_i64(),Some(7));
    assert!(out.join("resources.tsv").exists());
    std::fs::remove_dir_all(out).unwrap();
}
