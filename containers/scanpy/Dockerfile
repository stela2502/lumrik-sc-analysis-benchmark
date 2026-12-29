FROM python:3.13-slim-bookworm
ARG SCANPY_VERSION=1.13.1
ENV PYTHONNOUSERSITE=1 PIP_NO_CACHE_DIR=1 MPLBACKEND=Agg
RUN apt-get update \
 && apt-get install -y --no-install-recommends libgomp1 \
 && rm -rf /var/lib/apt/lists/* \
 && python -m pip install --only-binary=:all: \
      "scanpy==${SCANPY_VERSION}" igraph leidenalg scikit-misc harmonypy \
 && python -m pip check
COPY smoke.py /opt/benchmark/smoke.py
CMD ["python", "--version"]
