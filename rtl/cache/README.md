# `rtl/cache/` — Instruction and data caches

## What lives here
I$, D$, their miss FSMs, the `Zicbom` engine, and the AXI adapters that sit behind them.

## What does *not* live here
The SRAM primitive itself — every array goes through `rtl/common/meds_s1_sram.sv`.

## How to add something
Caches are parameterised: size, ways and line length are parameters, never literals. Read latency is one cycle everywhere.

## What is here today

Merged and unit-tested, **not connected to the core**: `s1_cpu` has plain MEM-REQ ports and no
cache behind them, so no architectural test exercises anything in this directory.

| File | Status | Is |
|---|---|---|
| `s1_icache.sv`, `s1_icache_controller.sv`, `s1_icache_datapath.sv` | WIP — R-03 | the instruction cache. Its open review items are on [its page](../../docs/modules/s1_icache.md) |
| `s1_dcache_basic.sv` | WIP | a first data cache. [page](../../docs/modules/s1_dcache_basic.md) |

## Catalogue projects that land here
R-03 caches, Zicbom and the SRAM wrapper

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
