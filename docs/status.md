# Status: what exists today

The [specification](../specs/MEDS-S1-SPECIFICATION.md) describes the platform MEDS-S1 is meant to
become. This page says how much of it is in the repository now. When the two disagree about what
*is*, this page is right; when they disagree about what *should be*, the specification is.

**Last checked against the code:** December 2026, for the first release.

## The first release in one table

| | Status |
|---|---|
| **S1 core**: five stages, `RV64IAC_Zicsr_Zifencei`, machine mode | **done and tested**: 170 / 170 architectural tests |
| **Machine-mode CSRs, traps, interrupts** | **done and tested** |
| **CLINT** (timer and software interrupts) | **done and tested** |
| Bridge from the core's memory port to AXI4-Lite | done, unit-tested |
| Multiply / divide (RV64M) | not built. The instructions trap as illegal |
| Caches | written and unit-tested, **not connected** to the core |
| User mode, PMP | not in this build |
| The SoC around the core: bus, UART, generator, software, boards | not built |

## Module by module

**Done** means: lint-clean, has a unit testbench that passes, has a documentation page, and — for
everything inside `s1_cpu` — passes the architectural tests as part of the core.

### In the core, and tested

| Module | Is |
|---|---|
| [`s1_cpu`](modules/s1_cpu.md) | the processor: pipeline + CSR block. Instantiate this |
| [`s1_core`](modules/s1_core.md) | the five-stage pipeline |
| [`s1_fetch`](modules/s1_fetch.md), [`s1_rvc_expand`](modules/s1_rvc_expand.md) | IF |
| [`s1_id`](modules/s1_id.md), [`s1_decode`](modules/s1_decode.md), [`s1_hazard`](modules/s1_hazard.md), [`s1_regfile`](modules/s1_regfile.md) | ID |
| [`s1_execute`](modules/s1_execute.md), [`s1_alu`](modules/s1_alu.md) | EX |
| [`s1_mem`](modules/s1_mem.md) | MEM, with the store buffer |
| [`s1_wb`](modules/s1_wb.md) | WB |
| [`s1_csr`](modules/s1_csr.md), [`s1_csr_file`](modules/s1_csr_file.md), [`s1_csr_legalize`](modules/s1_csr_legalize.md), [`s1_trap_unit`](modules/s1_trap_unit.md), [`s1_irq_prio`](modules/s1_irq_prio.md) | CSRs, traps, interrupts |
| [`meds_s1_sram`](modules/meds_s1_sram.md) | the RAM wrapper the register file uses (simulation model; FPGA and ASIC versions to come) |

### Around the core, and tested

| Module | Is |
|---|---|
| [`meds_s1_clint`](modules/meds_s1_clint.md) | timer and software interrupts |
| [`meds_s1_lite_regif`](modules/meds_s1_lite_regif.md) | the AXI4-Lite register interface every peripheral uses |
| [`meds_s1_mem_lite_bridge`](modules/meds_s1_mem_lite_bridge.md) | core memory port → AXI4-Lite |

### Merged, not connected

These were contributed, reviewed and merged, and each passes its own testbench. They are not yet
part of the processor, so no architectural test exercises them.

| Module | Is | What is missing |
|---|---|---|
| [`s1_icache`](modules/s1_icache.md) (+ controller, datapath) | instruction cache | connecting it between `imem` and memory; its open review items are on its page |
| [`s1_dcache_basic`](modules/s1_dcache_basic.md) | a first data cache | the same, on `dmem` |
| [`s1_lsu_controller`](modules/s1_lsu_controller.md), [`s1_lsu_datapath`](modules/s1_lsu_datapath.md) | a separate load/store unit | the pipeline's `s1_mem` already does this job; these wait for a decision on which design carries forward |

### Skeleton only

| Module | Is |
|---|---|
| [`meds_s1_plic`](modules/meds_s1_plic.md) | the external-interrupt controller. Its ports are fixed; the logic is not written |

## Against the specification

| Spec | Says | Today |
|---|---|---|
| §2.1 | `RV64IMAC` with Zicbom, Zicboz | `RV64IAC`. M and the cache-block operations decode and are **illegal** until something executes them |
| §6, §9 | out-of-order completion through an 8-entry completion buffer | **in-order completion**, commit in WB. No completion buffer. See [ADR-0004](adr/0004-in-order-completion.md), which is still *Proposed*; a completion-buffer design study is in `docs/modules/` |
| §7 | the five stages | built as specified |
| §8.1 | EX→EX and MEM→EX forwarding | forwarding from EX/MEM only |
| §8.2 | load-use penalty 1, mispredict 2 | load-use **2**, mispredict 2 |
| §10 | machine and user mode; S-mode CSRs present | machine mode. User mode is in the RTL behind `U_MODE_PRESENT`, off, not verified. S-mode CSRs are in the table behind `S_MODE_PRESENT`, which nothing sets |
| §10 | the CSR file inside the core | outside it, at ports of `s1_core`; `s1_cpu` joins the two |
| §11 | 16 PMP regions; PMA checks | no PMP. The PMA query is a port: the system answers it |
| §12 | `mhpmcounter3–15` with event selectors | `mcycle`, `minstret`, `mcountinhibit` work. The others read zero; the event signals exist and stop at `s1_cpu` |
| §13 | debug mode, triggers | not built |
| §14 | load/store unit | `s1_mem` |
| §15 | I-cache, D-cache | merged, not connected (above) |
| §16 | MMU | not built (planned for a later phase) |
| §18 | 256-bit AXI4 backbone, AXI4-Lite peripherals | AXI4-Lite peripherals only, 64-bit data, reached through the bridge |
| §19 | MXIF coprocessor port | the port is on `s1_core`, tied off |
| §20 | accelerator socket | not built |
| I6 | RVFI trace | driven for every committed instruction; the CSR groups of the trace are not |

## Known limitations of this release

- **A load from a device register can be repeated.** If an interrupt is taken while such a load is
  in WB, the load is executed again after the handler returns, and the device sees two reads.
  The CLINT has no register with a read side effect, so nothing built today is affected.
- **A committed store that fails on the bus is reported imprecisely**, on `store_err_o`. The
  memory-map query exists to prevent this: an unmapped address must be refused there.
- **A CSR write does not flush the instructions behind it.** In this build that is harmless; a
  build with user mode must add the flush. See [`s1_csr`](modules/s1_csr.md).
- **Not synthesised.** No timing or area number is claimed.
- **No co-simulation.** The architectural tests check results, not every committed instruction
  against a reference trace.

## Decisions that are still open

| What | Where |
|---|---|
| In-order completion instead of a completion buffer | [ADR-0004](adr/0004-in-order-completion.md), *Proposed*. The core is built on it |
| 64-bit AXI4-Lite data for peripherals, and a single-hart CLINT | [ADR-0005](adr/0005-peripheral-bus-and-clint.md), *Proposed*. The peripherals are built on it |
| The scope of v1.0 | [`specs/SCOPE_CONTRACT.md`](../specs/SCOPE_CONTRACT.md), not yet signed |
| Split misaligned accesses, or trap them | a proposal on the [`s1_mem`](modules/s1_mem.md) page |

## What comes next

Roughly in the order that unblocks the most:

1. **Co-simulation** (project R-05), so that long programs can be checked instruction by
   instruction.
2. **A multiplier/divider** on the `md_*` port, which turns the core into `RV64IMAC`.
3. **Connect the caches.**
4. **User mode and PMP**, with an architectural-test configuration that proves them.
5. **The SoC**: the bus, a UART, the PLIC, and the generator that ties them together.

The full list of projects, with owners, is in [`PROJECTS.md`](../PROJECTS.md).
