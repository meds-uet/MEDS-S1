# `docs/modules/` — Module documentation

## What lives here
One page per RTL module: interface contract, parameters, latency, exceptions, verification status. `TEMPLATE.md` is the required shape.

## What does *not* live here
Tutorials.

## How to add something
NFR-7: every module has one before its PR merges. CI checks presence, reviewers check content.

## The modules

For a guided tour of the processor, start at [The core at a glance](../core/index.md). These pages
are the reference: one per module, with its ports, behaviour and test status.

**The processor**

| Module | Is |
|---|---|
| [`s1_cpu`](s1_cpu.md) | the pipeline plus the CSR block: the module a system instantiates |
| [`s1_core`](s1_core.md) | the five-stage pipeline |
| [`s1_csr`](s1_csr.md) | CSRs, traps and interrupts, beside the pipeline |

**Pipeline stages**

| Stage | Modules |
|---|---|
| IF | [`s1_fetch`](s1_fetch.md), [`s1_rvc_expand`](s1_rvc_expand.md) |
| ID | [`s1_id`](s1_id.md), [`s1_decode`](s1_decode.md), [`s1_hazard`](s1_hazard.md), [`s1_regfile`](s1_regfile.md) |
| EX | [`s1_execute`](s1_execute.md), [`s1_alu`](s1_alu.md) |
| MEM | [`s1_mem`](s1_mem.md) |
| WB | [`s1_wb`](s1_wb.md) |

**CSRs and traps**

| Module | Is |
|---|---|
| [`s1_csr_file`](s1_csr_file.md) | the CSRs and their access rules |
| [`s1_csr_legalize`](s1_csr_legalize.md) | keeps WARL fields legal |
| [`s1_trap_unit`](s1_trap_unit.md) | trap entry, `MRET`, the privilege mode |
| [`s1_irq_prio`](s1_irq_prio.md) | which pending interrupt is taken |

**Bus, peripherals, memory**

| Module | Is |
|---|---|
| [`meds_s1_mem_lite_bridge`](meds_s1_mem_lite_bridge.md) | the core's memory port to AXI4-Lite |
| [`meds_s1_lite_regif`](meds_s1_lite_regif.md) | the AXI4-Lite register interface every peripheral uses |
| [`meds_s1_clint`](meds_s1_clint.md) | timer and software interrupts |
| [`meds_s1_plic`](meds_s1_plic.md) | external interrupt controller: skeleton |
| [`meds_s1_sram`](meds_s1_sram.md) | the wrapper every memory goes through |

**Merged, not connected to the core yet**

| Module | Is |
|---|---|
| [`s1_icache`](s1_icache.md), [`s1_icache_controller`](s1_icache_controller.md), [`s1_icache_datapath`](s1_icache_datapath.md) | instruction cache |
| [`s1_dcache_basic`](s1_dcache_basic.md) | a first data cache |
| [`s1_lsu_controller`](s1_lsu_controller.md), [`s1_lsu_datapath`](s1_lsu_datapath.md) | a separate load/store unit |

## Catalogue projects that land here
M-13 documentation sweep

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
