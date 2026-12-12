# `verif/unit/` — Layer 1 — unit testbenches

## What lives here
One self-checking testbench per RTL module, named `tb_<module>.sv`. `tb_s1_alu.sv` is the worked reference — copy its shape.

## What does *not* live here
Anything needing a full SoC. That is layer 2 or 3.

## How to add something
Copy `tb_s1_alu.sv`. Derive expectations from parameters, not constants. Print `=== PASS : <n> checks ===` and exit non-zero on failure — the runner requires both.

## Running them

```bash
make test-unit                    # all of them, in parallel; ends with "22/22 passed"
make test-unit TB=tb_s1_fetch     # one
```

The runner (`scripts/run_unit_tests.py`) compiles each `tb_*.sv` here against the whole RTL tree,
so a testbench needs no file list. Build output and logs are in `build/unit/<tb>/`. The slowest,
`tb_s1_fetch`, takes about four minutes; the whole suite about five on eight cores.

A unit test tells you a module meets its own contract. Whether the modules work *together* is what
the architectural tests check: [`verif/ACT4/`](../ACT4/README.md).

## Catalogue projects that land here
M-05 PMA check unit · M-06 ALU and forwarding

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
