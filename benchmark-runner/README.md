# benchmark-runner

Cross-platform Rust command profiler for Linux, Windows and macOS. Extract this directory into the benchmark repository. Build with `cargo build --release` from this directory. Commit the generated Cargo.lock for reproducibility.

```sh
cargo build --release --target x86_64-unknown-linux-musl
```
Requires the installed Rust target and MUSL linker. Native builds use `cargo build --release` (Windows executable has `.exe`).

From the benchmark repository root:

```sh
apptainer exec images/seurat.sif ./benchmark-runner/target/x86_64-unknown-linux-musl/release/benchmark-runner --output results/seurat -- Rscript workflows/seurat/analysis.R
```

Use the same runner for Python and sc-analysis, or execute it directly on the host. Output directory should be unique per run; existing output files are overwritten. Child stdout/stderr go directly to files, avoiding pipe deadlocks. No shell is inserted. Standard input is closed.

Outputs: command.json, system.json, resources.tsv, processes.tsv, stdout.log, stderr.log, summary.json. Memory units are bytes, elapsed time seconds, CPU percent may exceed 100 across cores. Linux PSS/USS/swap come from smaps_rollup; missing values are blank, and aggregate private metrics are blank if any process is unreadable. System memory is equivalent in purpose to free, not container-exclusive. RSS sum can double count shared pages. CPU and I/O samples are not lifetime totals; CPU first sample may be zero. Sampling is best effort, and short-lived or detached descendants can escape detection. Monitoring stops when the launched root exits; use commands that wait for their workers. Sampled peaks are lower bounds, and the RSS integral covers only intervals between nonempty samples. No claim of identical memory accounting across OSes. No cgroup or Windows Job Object containment yet. Polling adds overhead; measure it separately. The runner is excluded from process-tree metrics but not system-wide memory.

## Smoke tests

`cargo test` runs the integration tests. Native compilation and MUSL/Apptainer execution should be verified before publication.
