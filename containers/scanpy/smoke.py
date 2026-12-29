import importlib.metadata as md

import anndata
import h5py
import harmonypy
import igraph
import leidenalg
import numpy as np
import scanpy as sc
import scipy.sparse as sp
import skmisc

rng = np.random.default_rng(42)
counts = rng.poisson(np.linspace(0.5, 8, 120), size=(80, 120))
adata = anndata.AnnData(sp.csr_matrix(counts.astype(np.float32)))
sc.pp.normalize_total(adata, target_sum=10000)
sc.pp.log1p(adata)
sc.pp.highly_variable_genes(adata, n_top_genes=40, flavor="seurat")
sc.pp.pca(adata, n_comps=5, random_state=42)
sc.pp.neighbors(adata, n_neighbors=5, n_pcs=5, random_state=42)
sc.tl.leiden(adata, flavor="igraph", n_iterations=2, directed=False, random_state=42)
sc.tl.umap(adata, random_state=42)
assert adata.obsm["X_umap"].shape == (80, 2)
assert np.isfinite(adata.obsm["X_umap"]).all()
assert len(adata.obs["leiden"]) == 80
print("Scanpy", md.version("scanpy"), "smoke test passed")
