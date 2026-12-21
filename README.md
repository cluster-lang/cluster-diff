# `cluster-diff` — Smart Semantic Diff for Code, JSON, YAML, CSV, Images & PDFs

> **Status:** This project is under active development — new features will be continuously added over time, and it is **ready for testing and real-world use**.

`cluster-diff` is a single, zero-dependency, **389 KB** native CLI tool written in pure **Cluster** (`cl`) that replaces `diff`, `colordiff`, `jd`, `csvdiff`, `pixelmatch`, and `diff-pdf` in one CI/developer binary.

---

## Features

- **Text & Source Code Diff**
  - Colored unified diff (`-U N`), side-by-side view (`-y` / `--side-by-side`), and **inline character/word highlighting** on modified lines.
  - Whitespace (`-w`), blank-line (`-B`), and case-insensitive (`-i`) modes.
- **Structural JSON & YAML Diff**
  - **Key-order independent** object comparison (reordered keys do not trigger false positives).
  - Exact JSONPath reporting (`$.users[2].role: "viewer" -> "admin"`) and `--ignore-key <k>` filtering (e.g., ignore `timestamp`).
- **Tabular CSV / TSV Diff**
  - Header-aware cell comparison + **primary-key row matching (`--key id`)** so inserted/reordered rows match cleanly without cascading diffs.
- **Visual Image Pixel Diff (PNG, BMP, PPM/PGM)**
  - Pure-Cluster PNG/BMP/PPM decoder with `--threshold <N>` tolerance.
  - Reports changed pixel count, `%`, max delta, MAE, and PSNR (dB).
  - Generates a **visual diff PNG (`--out-img diff.png`)** highlighting changed pixels in magenta over dimmed grayscale.
- **PDF Page-by-Page Text Diff**
  - Pure-Cluster PDF stream & `/FlateDecode` extractor that compares PDFs page-by-page.
- **CI-Ready Outputs & Exit Codes**
  - Standalone dark-mode HTML report (`--html report.html`), machine-readable `--json`, `--stat`, `-q`/`--quiet`, and recursive directory diff.
  - POSIX exit codes: `0` = identical, `1` = differences found, `2` = error.

---

## Quick Usage

```bash
# Auto-detect by extension (text, json, yaml, csv, png/bmp/ppm, pdf, or directories)
cluster-diff fileA fileB

# Side-by-side code diff + HTML report
cluster-diff -y --html report.html old.cl new.cl

# Structural JSON diff ignoring dynamic timestamps
cluster-diff --ignore-key updated_at api_v1.json api_v2.json

# Primary-key CSV diff
cluster-diff --key id users_before.csv users_after.csv

# Visual PNG pixel diff with magenta highlight output
cluster-diff --threshold 2 --out-img diff.png shot_a.png shot_b.png

# PDF page-by-page diff
cluster-diff invoice_v1.pdf invoice_v2.pdf
```

---

## Building from Source

```bash
# Linux (x86_64 native)
cl build --llvm -O2 src/main.cl -o bin/cluster-diff

# Run full test suite (36 assertions across all 6 diff engines)
bash tests/run_all.sh
```

Cross-platform artifacts:
- Linux: `bin/cluster-diff`
- Windows: `bin/cluster-diff.exe`
- macOS (`arm64`): `dist/darwin-arm64/cluster-diff.o` (linked automatically via `.github/workflows/release.yml`)

---

## License

Non-Commercial License — Copyright (c) 2026 `zk-mohammad` (`zk-mohammad@proton.me`). See [LICENSE](LICENSE) for details.
