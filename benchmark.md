# `cluster-diff` Benchmark & Feature Comparison

All benchmarks were measured on Linux (`x86_64`) comparing `cluster-diff v1.0.0` (`bin/cluster-diff`, 389 KB native LLVM `-O2` binary, zero dependencies) against GNU `diff` (C) and Python 3 (`difflib`, `json`, `csv`).

---

## 1. Cold-Start / Wake-Up Overhead + Combined Total Time

In CI/CD pipelines and pre-commit hooks, a diff tool is invoked per file or per commit—making process wake-up time critical alongside processing time.

| Workload | Tool | Wake-Up (min / avg) | Task Time (avg) | **Combined Total (Wake-Up + Task)** | Binary / Runtime Size |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **Cold Start (`--version` / `pass`)** | **`cluster-diff` (Cluster)** | **0.31 ms / 0.39 ms** | — | **0.39 ms** | **389 KB (0 deps)** |
| Cold Start | `diff` (GNU C) | 1.86 ms / 3.48 ms | — | 3.48 ms | ~220 KB + glibc |
| Cold Start | `python3` | 7.34 ms / 8.10 ms | — | 8.10 ms | ~50+ MB runtime |
| **500-Line Text Diff** | **`cluster-diff` (Cluster)** | 0.39 ms | 5.55 ms | **5.94 ms** | **389 KB** |
| 500-Line Text Diff | `diff -u` (GNU C) | 3.48 ms | 1.39 ms | 4.87 ms | System C |
| 500-Line Text Diff | `python3 (difflib)` | 8.10 ms | 21.04 ms | 29.14 ms | Python 3 |
| **200-Key Reordered JSON Diff** | **`cluster-diff` (Cluster)** | 0.39 ms | 2.48 ms | **2.87 ms** | **389 KB** |
| 200-Key Reordered JSON Diff | `python3 (json)` | 8.10 ms | 17.38 ms | 25.48 ms | Python 3 |
| **500-Row Keyed CSV Diff** | **`cluster-diff` (Cluster)** | 0.39 ms | 2.95 ms | **3.34 ms** | **389 KB** |
| 500-Row Keyed CSV Diff | `python3 (csv)` | 8.10 ms | 18.43 ms | 26.53 ms | Python 3 |

> **Summary:** `cluster-diff` wakes up **~20× faster** than Python 3 (`0.39 ms` vs `8.10 ms`) and completes JSON/CSV semantic diffs **~8×–9× faster** end-to-end (`2.87 ms` vs `25.48 ms` for JSON; `3.34 ms` vs `26.53 ms` for CSV).

---

## 2. Direct Feature Comparison

| Feature | `cluster-diff` | GNU `diff` | `jq` / Python `json` | `odiff` / `pixelmatch` | `diff-pdf` |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Colored Unified & Side-by-Side Text Diff** | ✅ | ✅ (no color by default) | ❌ | ❌ | ❌ |
| **Inline Character / Word Highlighting** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Structural JSON Diff (Key-Order Independent)** | ✅ | ❌ | ⚠️ (needs custom script) | ❌ | ❌ |
| **Structural YAML Diff (`--ignore-key`)** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Primary-Key CSV/TSV Diff (`--key id`)** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Image Pixel Diff + Visual Diff PNG (`--out-img`)** | ✅ (PNG/BMP/PPM) | ❌ | ❌ | ✅ | ❌ |
| **PDF Page-by-Page Text Diff** | ✅ | ❌ | ❌ | ❌ | ✅ |
| **Standalone Dark-Mode HTML Report (`--html`)** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Machine-Readable JSON Output (`--json`)** | ✅ | ❌ | ⚠️ | ⚠️ | ❌ |
| **Recursive Directory Diff** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Single Zero-Dependency Native Binary** | ✅ (389 KB) | ✅ | ❌ | ⚠️ (Node/C libs) | ❌ (Poppler/Cairo) |
