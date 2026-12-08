# `scripts/` — Build and check tooling

## What lives here
Documentation build, figure generation, the unit-test runner and the structure checker.

## What does *not* live here
The SoC generator (`gen/`).

## How to add something
Every script is runnable standalone and from the Makefile, and prints something useful with no arguments.

## Contents

| Script | `make` | Does |
|---|---|---|
| `check_structure.py` | `check` | the repository's structural rules (S1–S10): naming, headers, file placement, size |
| `check_docs.py` | `check` | every RTL module has a page under `docs/modules/` |
| `gen_projects_index.py` | `check`, `projects` | `PROJECTS.md` from the project catalogue |
| `gen_csr_reference.py` | `check`, `csr-gen` | `docs/core/csr-reference.md` from the CSR table |
| `run_unit_tests.py` | `test-unit` | builds and runs every `verif/unit/tb_*.sv` |
| `run_act4.py` | `act4`, `act4-run` | builds the ACT4 harness, runs the test programs in parallel, writes the report |
| `elf2hex.py` | (used by the two above and below) | an ELF's memory image as a `$readmemh` file; no binutils needed |
| `gen_pipeline_traces.py` | `pipeline-traces` | runs the demo programs in `docs/figures/pipeline/` on the RTL and records the pipeline, clock by clock |
| `gen_pipeline_charts.py` | `figures` | draws the pipeline charts from those records, and checks each caption against them |
| `gen_core_figures.py` | `figures` | the block diagrams of the core |
| `gen_diagrams.py` | `figures` | the specification's figures |
| `svgkit.py` | — | the small SVG toolkit the three figure generators share |
| `build_pdf.py` | `pdf`, `docs` | the specification PDF |
| `gen_project_catalogue.py` | `catalogue` | the project catalogue PDF |
| `mkdocs_hooks.py` | `site` | build-time link fixes for the documentation site |

## Catalogue projects that land here
M-10 · R-04

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../PROJECTS.md)*
