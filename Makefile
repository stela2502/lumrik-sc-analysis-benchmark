SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

APPTAINER ?= apptainer
LUMRIK_VERSION ?= v1.6.0
LUMRIK_URI ?= docker://ghcr.io/stela2502/lumrik:$(LUMRIK_VERSION)
IMAGE := images/lumrik-$(LUMRIK_VERSION).sif
# Versioned static profiler for Linux (Indigo and analysis containers).
RUNNER_VERSION ?= v0.1.0
RUNNER_ARCH ?= $(shell uname -m)
RUNNER_TARGET := $(RUNNER_ARCH)-unknown-linux-musl
RUNNER_ASSET := lumetrik-$(RUNNER_VERSION)-$(RUNNER_TARGET)
RUNNER := bin/$(RUNNER_ASSET)
RUNNER_CHECKSUM := provenance/$(RUNNER_ASSET).sha256
RUNNER_RELEASE_URL ?= https://github.com/stela2502/lumetrik/releases/download/$(RUNNER_VERSION)
# Published analysis-image release (independent of Lumrik and Lumetrik).
ANALYSIS_ENV_VERSION ?= env-v1
ANALYSIS_RELEASE_URL ?= https://github.com/stela2502/lumrik-sc-analysis-benchmark/releases/download/$(ANALYSIS_ENV_VERSION)
ANALYSIS_IMAGE_BASE ?= docker://ghcr.io/stela2502/lumrik-sc-analysis-benchmark
SCANPY_IMAGE := images/scanpy-$(ANALYSIS_ENV_VERSION).sif
SEURAT_IMAGE := images/seurat-$(ANALYSIS_ENV_VERSION).sif
HARMONY_REPO := https://github.com/immunogenomics/harmony2019.git
HARMONY_DIR := datasets/harmony2019
DONORS := 1 2 3 4
PBMC := $(foreach n,$(DONORS),datasets/pbmc/donor$(n).h5)

.PHONY: help setup init download images pbmc harmony verify footprint runner verify-runner analysis-images verify-analysis-images analysis-footprint
help:
	@printf '%s\n' 'make setup      Download data, Lumrik image and profiler, then verify' 'make download   Download both published datasets' 'make images     Pull released Lumrik image' 'make analysis-images  Pull tested Scanpy and Seurat images' 'make verify-analysis-images  Verify SIF checksums and tool versions' 'make analysis-footprint  Measure the two analysis image sizes' 'make runner     Download and verify the pinned static profiler' 'make verify     Check recorded checksums and executable' 'make footprint  Measure Lumrik image and executable sizes'

setup: init download images runner
	$(MAKE) verify

init:
	@mkdir -p images datasets/pbmc provenance results workflows bin
	@touch .gitignore
	@for p in /images/ /datasets/ /results/ /bin/; do grep -Fxq "$$p" .gitignore || echo "$$p" >> .gitignore; done

images: $(IMAGE)
$(IMAGE): | init
	$(APPTAINER) pull "$@.tmp.sif" "$(LUMRIK_URI)"
	mv "$@.tmp.sif" "$@"
	sha256sum "$@" > provenance/lumrik-$(LUMRIK_VERSION).sha256
	printf '%s\n' '$(LUMRIK_URI)' > provenance/lumrik-$(LUMRIK_VERSION).uri

# Override individual URLs on the command line if 10x changes its paths.
# Default paths follow the published Cell Ranger 9 web-summary naming pattern;
# direct H5 endpoints have not been independently verified.
$(foreach n,$(DONORS),$(eval DONOR$(n)_URL ?= https://cf.10xgenomics.com/samples/cell-exp/9.0.0/5k_Human_Donor$(n)_PBMC_3p_gem-x_5k_Human_Donor$(n)_PBMC_3p_gem-x/5k_Human_Donor$(n)_PBMC_3p_gem-x_5k_Human_Donor$(n)_PBMC_3p_gem-x_count_sample_filtered_feature_bc_matrix.h5))

datasets/pbmc/donor%.h5: | init
	curl --fail --location --retry 3 --output "$@.part" "$(DONOR$*_URL)"
	python3 -c 'import sys; assert open(sys.argv[1], "rb").read(8) == b"\x89HDF\r\n\x1a\n", "Not an HDF5 file"' "$@.part"
	mv "$@.part" "$@"
	sha256sum "$@" > provenance/donor$*.sha256
	printf '%s\n' '$(DONOR$*_URL)' > provenance/donor$*.url

pbmc: $(PBMC)
	@printf 'donor\tsex\tage_range\n1\tmale\t18-35\n2\tmale\t18-35\n3\tfemale\t36-50\n4\tfemale\t36-50\n' > provenance/pbmc-donors.tsv

harmony: | init
	@if [[ ! -d $(HARMONY_DIR)/.git ]]; then GIT_LFS_SKIP_SMUDGE=1 git clone $(HARMONY_REPO) $(HARMONY_DIR); fi
	@if [[ -s provenance/harmony2019.commit ]]; then git -C $(HARMONY_DIR) checkout --detach "$$(cat provenance/harmony2019.commit)"; else git -C $(HARMONY_DIR) rev-parse HEAD > provenance/harmony2019.commit; fi
	git -C $(HARMONY_DIR) lfs pull --include='data/figure4/**' --exclude=''
	git -C $(HARMONY_DIR) lfs fsck --pointers HEAD
	@test -d $(HARMONY_DIR)/data/figure4
	@find $(HARMONY_DIR)/data/figure4 -type f -print0 | sort -z | xargs -0 -r sha256sum > provenance/harmony-figure4.sha256.tmp
	@test -s provenance/harmony-figure4.sha256.tmp
	@if [[ -f provenance/harmony-figure4.sha256 ]]; then cmp provenance/harmony-figure4.sha256 provenance/harmony-figure4.sha256.tmp; rm provenance/harmony-figure4.sha256.tmp; else mv provenance/harmony-figure4.sha256.tmp provenance/harmony-figure4.sha256; fi

download: pbmc harmony

# The release checksum is retained in provenance; never silently replace it.
runner: | init
	@case "$(RUNNER_ARCH)" in x86_64|aarch64) ;; *) echo "Unsupported Linux runner architecture: $(RUNNER_ARCH)" >&2; exit 1;; esac
	@if [[ ! -f "$(RUNNER)" || ! -f "$(RUNNER_CHECKSUM)" ]]; then \
	    tmp=$$(mktemp -d bin/.runner.XXXXXX); trap 'rm -rf "$$tmp"' EXIT; \
	    curl --fail --location --retry 3 --output "$$tmp/$(RUNNER_ASSET)" "$(RUNNER_RELEASE_URL)/$(RUNNER_ASSET)"; \
	    curl --fail --location --retry 3 --output "$$tmp/$(RUNNER_ASSET).sha256" "$(RUNNER_RELEASE_URL)/$(RUNNER_ASSET).sha256"; \
	    awk -v asset="$(RUNNER_ASSET)" 'NF == 2 && $$2 == asset && length($$1) == 64 && $$1 ~ /^[a-f0-9]+$$/ { ok++ } END { exit !(NR == 1 && ok == 1) }' "$$tmp/$(RUNNER_ASSET).sha256"; \
	    if [[ -f "$(RUNNER_CHECKSUM)" ]]; then cmp "$(RUNNER_CHECKSUM)" "$$tmp/$(RUNNER_ASSET).sha256"; fi; \
	    (cd "$$tmp" && sha256sum --check "$(RUNNER_ASSET).sha256"); \
	    chmod 755 "$$tmp/$(RUNNER_ASSET)"; \
	    [[ "$$("$$tmp/$(RUNNER_ASSET)" --version)" == "lumetrik $(patsubst v%,%,$(RUNNER_VERSION))" ]]; \
	    mv "$$tmp/$(RUNNER_ASSET)" "$(RUNNER)"; \
	    if [[ ! -f "$(RUNNER_CHECKSUM)" ]]; then mv "$$tmp/$(RUNNER_ASSET).sha256" "$(RUNNER_CHECKSUM)"; fi; \
	fi
	$(MAKE) verify-runner

verify-runner:
	cd bin && sha256sum --check "../$(RUNNER_CHECKSUM)"
	@test "$$("$(RUNNER)" --version)" = "lumetrik $(patsubst v%,%,$(RUNNER_VERSION))"
	"$(RUNNER)" --version

verify: verify-runner
	sha256sum -c provenance/lumrik-$(LUMRIK_VERSION).sha256 provenance/donor{1,2,3,4}.sha256 provenance/harmony-figure4.sha256
	$(APPTAINER) exec --cleanenv "$(IMAGE)" sc-analyse --version

footprint: images
	stat -c 'Image bytes: %s' "$(IMAGE)"
	$(APPTAINER) exec --cleanenv "$(IMAGE)" sh -c 'p=$$(command -v sc-analyse); stat -Lc "Executable bytes: %s" "$$p"; ldd "$$p" || true'

# Resolve release references once and pull by immutable OCI digest. The SIF
# checksum identifies the locally converted file, not the upstream OCI image.
analysis-images: | init
	@for tool in scanpy seurat; do \
	    image="images/$$tool-$(ANALYSIS_ENV_VERSION).sif"; \
	    uri_file="provenance/$$tool-$(ANALYSIS_ENV_VERSION).uri"; \
	    checksum="provenance/$$tool-$(ANALYSIS_ENV_VERSION).sha256"; \
	    if [[ -f "$$image" && ( ! -f "$$checksum" || ! -f "$$uri_file" ) ]]; then echo "Missing provenance for $$image; refusing to overwrite or relabel it" >&2; exit 1; fi; \
	    tmp=$$(mktemp -d images/.analysis.XXXXXX); trap 'rm -rf "$$tmp"' EXIT; \
	    if [[ -f "$$uri_file" ]]; then cp "$$uri_file" "$$tmp/uri"; \
	    else curl --fail --location --retry 3 --output "$$tmp/uri" "$(ANALYSIS_RELEASE_URL)/$$tool.uri"; fi; \
	    uri=$$(cat "$$tmp/uri"); prefix="$(ANALYSIS_IMAGE_BASE)/$$tool@"; \
	    [[ "$$uri" == "$$prefix"* && "$${uri#$$prefix}" =~ ^sha256:[a-f0-9]{64}$$ ]]; \
	    if [[ -f "$$image" && -f "$$checksum" ]]; then \
	        sha256sum --check "$$checksum"; \
	    else \
	        $(APPTAINER) pull "$$tmp/image.sif" "$$uri"; \
	        hash=$$(sha256sum "$$tmp/image.sif" | cut -d' ' -f1); \
	        printf '%s  %s\n' "$$hash" "$$image" > "$$tmp/checksum"; \
	        if [[ -f "$$checksum" ]]; then cmp "$$checksum" "$$tmp/checksum"; fi; \
	        mv "$$tmp/image.sif" "$$image"; \
	        if [[ ! -f "$$checksum" ]]; then mv "$$tmp/checksum" "$$checksum"; fi; \
	    fi; \
	    if [[ ! -f "$$uri_file" ]]; then mv "$$tmp/uri" "$$uri_file"; fi; \
	    rm -rf "$$tmp"; trap - EXIT; \
	done
	$(MAKE) verify-analysis-images

verify-analysis-images:
	sha256sum --check provenance/scanpy-$(ANALYSIS_ENV_VERSION).sha256 provenance/seurat-$(ANALYSIS_ENV_VERSION).sha256
	$(APPTAINER) exec --cleanenv "$(SCANPY_IMAGE)" python -c 'import importlib.metadata as m; print("Scanpy", m.version("scanpy"))'
	$(APPTAINER) exec --cleanenv "$(SEURAT_IMAGE)" Rscript --vanilla -e 'cat("Seurat", as.character(packageVersion("Seurat")), "\n")'

analysis-footprint: verify-analysis-images
	stat -c '%n: %s bytes' "$(SCANPY_IMAGE)" "$(SEURAT_IMAGE)"
