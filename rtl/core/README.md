# `rtl/core/` — S1-Core — the scalar RV64 CPU

## What lives here
The pipeline stages, the register file, the ALU, the CSR subsystem (`csr/`), the CPU that joins
them (`s1_cpu.sv`), and `s1_pkg.sv`, which holds every shared type.

## What does *not* live here
Caches (`rtl/cache/`), anything that speaks AXI directly — the pipeline speaks MEM-REQ only (INTERFACES.md §2).

## How to add something
Add the module, add its testbench, then add a row to the interface table below. Any new struct shared between two modules goes in `s1_pkg.sv`, never in a module file.

## Catalogue projects that land here
T-01 frontend · T-02 backend · T-03 CSR/traps · R-01 completion buffer + MXIF · R-02 LSU

## Module status

Status tags follow CODING_STANDARD.md §5. This table is the fastest way to see what exists.
For how the stages work together, read [the core at a glance](../../docs/core/index.md).

**In the processor.** Each has its own testbench, and all of them together pass the 170 RISC-V
architectural tests as `s1_cpu` (`make act4`).

| Module | Status | Project | Testbench (checks) | Docs |
|---|---|---|---|---|
| `s1_cpu.sv` | COMPLETE for the machine-mode build | T-02 / T-03 | `verif/ACT4/tb/tb_meds_s1_act.sv` (170 tests) | [page](../../docs/modules/s1_cpu.md) |
| `s1_core.sv` | COMPLETE for RV64IAC, machine mode | T-02 | through `s1_cpu` | [page](../../docs/modules/s1_core.md) |
| `s1_pkg.sv` | COMPLETE | — | n/a | shared types |
| `s1_fetch.sv` | COMPLETE in function; the `fetch_req`/`fetch_rsp` interface is not yet ratified | T-01 | `tb_s1_fetch` (369,828) | [page](../../docs/modules/s1_fetch.md) |
| `s1_rvc_expand.sv` | COMPLETE | T-01 | `tb_s1_rvc_expand` (112,384, exhaustive) | [page](../../docs/modules/s1_rvc_expand.md) |
| `s1_id.sv` | COMPLETE | T-02 | `tb_s1_id` (36 directed) | [page](../../docs/modules/s1_id.md) |
| `s1_decode.sv` | COMPLETE | T-02 | `tb_s1_decode` (930) | [page](../../docs/modules/s1_decode.md) |
| `s1_hazard.sv` | COMPLETE | T-02 | `tb_s1_hazard` (600,000) | [page](../../docs/modules/s1_hazard.md) |
| `s1_regfile.sv` | COMPLETE | T-02 | `tb_s1_regfile` (10,180) | [page](../../docs/modules/s1_regfile.md) |
| `s1_execute.sv` | COMPLETE | T-02 | `tb_s1_execute` (728,823) | [page](../../docs/modules/s1_execute.md) |
| `s1_alu.sv` | **COMPLETE — REFERENCE** | T-02 | `tb_s1_alu` (4,206) | [page](../../docs/modules/s1_alu.md) |
| `s1_mem.sv` | COMPLETE | R-02 | `tb_s1_mem` (4,521,986) | [page](../../docs/modules/s1_mem.md) |
| `s1_wb.sv` | COMPLETE | T-02 | `tb_s1_wb` (395,325) | [page](../../docs/modules/s1_wb.md) |
| `csr/s1_csr.sv` | COMPLETE for the machine-mode build | T-03 | through `s1_cpu` | [page](../../docs/modules/s1_csr.md) |
| `csr/s1_csr_file.sv` | COMPLETE for the machine-mode build | T-03 | `tb_s1_csr_file` (71,665) | [page](../../docs/modules/s1_csr_file.md) |
| `csr/s1_csr_legalize.sv` | COMPLETE for the machine-mode build | T-03 | through `tb_s1_csr_file` | [page](../../docs/modules/s1_csr_legalize.md) |
| `csr/s1_trap_unit.sv` | COMPLETE for the machine-mode build | T-03 | `tb_s1_trap_unit` (36,502) | [page](../../docs/modules/s1_trap_unit.md) |
| `csr/s1_irq_prio.sv` | COMPLETE | T-03 | `tb_s1_irq_prio` (10,485,774) | [page](../../docs/modules/s1_irq_prio.md) |

**Merged, not instantiated.** Unit-tested on their own; nothing in `s1_cpu` uses them.

| Module | Status | Project | Testbench (checks) | Docs |
|---|---|---|---|---|
| `s1_lsu_controller.sv` | WIP | R-02 | `tb_s1_lsu_controller` (173) | [page](../../docs/modules/s1_lsu_controller.md) |
| `s1_lsu_datapath.sv` | WIP | R-02 | through the controller's testbench | [page](../../docs/modules/s1_lsu_datapath.md) |

**Not written.**

| What | Project | Until then |
|---|---|---|
| a multiplier/divider on the `md_*` port | T-02 | RV64M instructions are illegal (`RV64M_EN = 0`) |
| PMP | R-02 | `pmp_allow_i` is tied to 1 in `s1_cpu` |
| completion buffer, MXIF port logic | R-01 | the core completes in order ([ADR-0004](../../docs/adr/0004-in-order-completion.md), proposed); the MXIF port is on `s1_core`, tied off |

Check counts are from Verilator 5.020, the CI version.

## Rules specific to this directory

1. **The pipeline never speaks AXI.** Memory ports use MEM-REQ (`specs/INTERFACES.md` §2). Coupling
   pipeline timing to bus latency is permanent, and every future bus change would touch the core.
2. **Every shared struct lives in `s1_pkg.sv`.** If two modules must agree on a shape, it goes in the
   package — a struct declared in a module file that another module also needs is how field-order
   bugs happen.
3. **`s1_alu.sv` is the style reference.** New modules are reviewed against it.
4. **The frontend sits behind `fetch_req`/`fetch_rsp`.** That interface is what makes the branch
   predictor a swappable v2 project rather than a pipeline rewrite — do not bypass it.

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
