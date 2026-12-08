# `rtl/core/` — S1-Core — the scalar RV64 CPU

## What lives here
Pipeline stages, register file, ALU, CSR file, completion buffer, LSU, MXIF port, and `s1_pkg.sv` which holds every shared type.

## What does *not* live here
Caches (`rtl/cache/`), anything that speaks AXI directly — the pipeline speaks MEM-REQ only (INTERFACES.md §2).

## How to add something
Add the module, add its testbench, then add a row to the interface table below. Any new struct shared between two modules goes in `s1_pkg.sv`, never in a module file.

## Catalogue projects that land here
T-01 frontend · T-02 backend · T-03 CSR/traps · R-01 completion buffer + MXIF · R-02 LSU

## Module status

Status tags follow CODING_STANDARD.md §5. This table is the fastest way to see what exists.

| Module | Status | Project | Testbench | Docs |
|---|---|---|---|---|
| `s1_pkg.sv` | COMPLETE | — | n/a | shared types |
| `s1_rvc_expand.sv` | COMPLETE | T-01 | `tb_s1_rvc_expand` (131177 checks, exhaustive) | [page](../../docs/modules/s1_rvc_expand.md) |
| `s1_alu.sv` | **COMPLETE — REFERENCE** | T-02 | `tb_s1_alu` (4206 checks) | [page](../../docs/modules/s1_alu.md) |
| `s1_fetch.sv` | WIP — unit-verified, fetch interface not yet ratified | T-01 | `tb_s1_fetch` (326434 checks) | [page](../../docs/modules/s1_fetch.md) |
| `s1_decode.sv` | COMPLETE | T-02 |`tb_s1_decode` (540 checks) | [page](../../docs/modules/s1_decode.md) |
| `s1_id.sv`, `s1_hazard.sv` | WIP | T-02 | `tb_s1_id`, `tb_s1_hazard` | [page](../../docs/modules/s1_id.md) |
| `s1_execute.sv` | WIP — unit-verified, needs `decoded_op_t` (#4) | T-02 | `tb_s1_execute` (594322 checks) | [page](../../docs/modules/s1_execute.md) |
| `s1_regfile.sv` | COMPLETE | T-02 | `tb_s1_regfile` (10180 checks) | [page](../../docs/modules/s1_regfile.md) |
| `csr/s1_csr_file.sv` | WIP | T-03 | `tb_s1_csr_file` (30 checks) | [page](../../docs/modules/s1_csr_file.md) |
| `csr/s1_csr_legalize.sv` | WIP | T-03 | through `tb_s1_csr_file` | [page](../../docs/modules/s1_csr_legalize.md) |
| `csr/s1_trap_unit.sv` | WIP | T-03 | `tb_s1_trap_unit` (~36.5k checks) | [page](../../docs/modules/s1_trap_unit.md) |
| `csr/s1_irq_prio.sv` | WIP | T-03 | `tb_s1_irq_prio` (10,485,774 checks) | [page](../../docs/modules/s1_irq_prio.md) |
| `s1_completion_buffer.sv` | TODO | **R-01 (critical path)** | | |
| `s1_mxif_port.sv` | TODO | **R-01 (critical path)** | | |
| `s1_mem.sv` | WIP — unit- and integration-verified | R-02 | `tb_s1_mem` (4139870 checks) | [page](../../docs/modules/s1_mem.md) |
| `s1_wb.sv` | WIP — unit- and integration-verified | T-02 | `tb_s1_wb` (336505 checks) | [page](../../docs/modules/s1_wb.md) |
| `s1_lsu.sv` | TODO | R-02 | | |
| `s1_pmp.sv` | TODO | R-02 | | |
| `s1_core.sv` | WIP — RV64I verified vs spike; M, A, C, interrupts not yet | T-02 / R-01 | `tb_s1_core` (`verif/cosim/`) | [page](../../docs/modules/s1_core.md) |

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
