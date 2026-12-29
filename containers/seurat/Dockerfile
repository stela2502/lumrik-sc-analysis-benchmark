FROM rocker/r2u:24.04
USER root
ENV DEBIAN_FRONTEND=noninteractive
# All R packages come from the r2u/Ubuntu binary APT repositories.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      r-cran-seurat r-cran-hdf5r r-cran-harmony \
 && rm -rf /var/lib/apt/lists/*
COPY smoke.R /opt/benchmark/smoke.R
CMD ["Rscript", "--version"]
