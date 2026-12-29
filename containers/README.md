# Minimal analysis environments

The comparison images are Linux amd64 containers built and tested by GitHub
Actions. No admin access, R installation or Python installation is needed on
Indigo.

- Scanpy: Python 3.13 slim, Scanpy 1.13.1, binary wheels only, Leiden/igraph,
  scikit-misc for Seurat v3 HVGs, h5py (via Scanpy), and harmonypy.
- Seurat: Rocker r2u (Ubuntu 24.04), precompiled Seurat, hdf5r and Harmony
  APT/R packages. Their actual installed versions are recorded at build time.
- The smoke tests run a small synthetic analysis, not a scientific benchmark.
- The previous ScanpyEcoSys recipe is the historical reference, but Jupyter,
  scVI, CellPhoneDB and unrelated packages are not installed here.

## Publish from GitHub

Push the workflow and container definitions. Wait for the main-branch CI
tests to pass. Then:

```sh
git tag -a env-v1 -m "Initial Scanpy and Seurat benchmark environments"
git push origin env-v1
```

This publishes two versioned GHCR images and a GitHub release containing their
digest-pinned URI files, package inventories and source commit. Set the GHCR
packages to public visibility if anonymous pulls are denied. Never move or
reuse an environment tag; increment it for a new build.

The upstream Python and r2u base tags and dependency repositories may change,
so rebuilding this recipe is not promised to produce identical bytes. Use the
published image digest for the actual experiment.

## Install on Indigo

```sh
git pull
make analysis-images APPTAINER=singularity
make analysis-footprint APPTAINER=singularity
```

Use APPTAINER=apptainer on hosts where Apptainer is installed. The Makefile
records the OCI digest reference and the locally converted SIF checksum in
provenance/. Keep the original SIFs with the experimental artifacts: SIF
conversion itself need not be byte-for-byte deterministic. A different SIF
checksum is rejected rather than silently replacing a recorded checksum.
If a deliberate new conversion is needed, preserve the old provenance and
record the new local checksum separately.

## Check the tools

```sh
singularity exec --cleanenv images/scanpy-env-v1.sif \
  python -c 'import importlib.metadata as m; print(m.version("scanpy"))'
singularity exec --cleanenv images/seurat-env-v1.sif \
  Rscript --vanilla -e 'print(packageVersion("Seurat"))'
```

Use Lumetrik inside each tool's image for the actual benchmarks. The analysis
scripts and common thread and resource allocation policy are separate from
these image definitions.
