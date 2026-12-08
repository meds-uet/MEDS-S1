# `s1_core`

| | |
|---|---|
| **Status** | COMPLETE for RV64IAC, machine mode — ACT4-verified inside `s1_cpu` |
| **Owner** | Ayesha Anwar (@ayeshaanwaar05) |
| **Backup** | _(assign)_ |
| **Project** | T-02 (backend) with T-01 (frontend), T-03 (CSR), R-02 (MEM) |
| **Spec** | SPEC §6–§12; INTERFACES.md I1, I2, I6, I7; [ADR-0004](../adr/0004-in-order-completion.md) |
| **Source** | `rtl/core/s1_core.sv` |
| **Testbench** | through [`s1_cpu`](s1_cpu.md): `verif/ACT4/tb/tb_meds_s1_act.sv` (`make act4`). `verif/cosim/tb_s1_core.sv` exists but is not wired up (R-05) |

## Purpose

The five-stage pipeline: `s1_fetch` → `s1_id` (`s1_decode`, `s1_hazard`) → `s1_execute` (`s1_alu`)
→ `s1_mem` → `s1_wb`, with `s1_regfile` beside them. It only wires the stages together. Everything
that is not a pipeline stage — the CSR file, the physical-memory checkers, a multiplier, a
coprocessor — is a **port**, so those attach at this boundary without editing a stage.

An SoC does not instantiate this module directly. It instantiates [`s1_cpu`](s1_cpu.md), which is
`s1_core` plus the CSR subsystem and the tie-offs.

![The S1 pipeline](../figures/core-01-pipeline.svg)

| Stage | Module | Holds the register | Page |
|---|---|---|---|
| IF | `s1_fetch` (with `s1_rvc_expand`) | IF/ID | [s1_fetch](s1_fetch.md) |
| ID | `s1_id` (with `s1_decode`, `s1_hazard`); `s1_regfile` | ID/EX | [s1_id](s1_id.md) |
| EX | `s1_execute` (with `s1_alu`) | EX/MEM | [s1_execute](s1_execute.md) |
| MEM | `s1_mem` | MEM/WB, store buffer | [s1_mem](s1_mem.md) |
| WB | `s1_wb` | none: it is combinational | [s1_wb](s1_wb.md) |

Each stage owns the register at its *output*. That is why there is no `s1_if_id.sv`: the IF/ID
register is inside `s1_fetch`.

## Interface contract

| Ports | Interface | Contract |
|---|---|---|
| `clk_i`, `rst_ni` | — | one clock domain; reset async assert, sync de-assert |
| `imem_*` | I2 MEM-REQ | fetch, read-only, one request outstanding; `valid` never a function of `ready`, payload held until accepted (R-C10) |
| `dmem_*` | I2 MEM-REQ | loads, drained stores; same rules; byte lanes AXI-style (byte A on lane A mod 8) |
| `csr_addr_o`, `csr_re_o`, `csr_we_o`, `csr_rdata_i`, `csr_illegal_i` | SPEC §10 | EX's CSR query, side-effect free, answered combinationally |
| `csr_commit_o`, `trap_req_o`, `mret_o`, `trap_vec_i`, `mepc_i` | SPEC §10.3 | WB's CSR write, trap and `MRET` requests; `trap_vec_i` may depend combinationally on `trap_req_o` |
| `priv_i`, `priv_data_i` | SPEC §10.1 | current privilege, and effective for loads/stores after MPRV |
| `irq_valid_i`, `irq_code_i` | I7 | a pending, enabled interrupt, already chosen; taken in WB |
| `instret_o`, `perf_*_o` | SPEC §12 | one instruction retired (not trapped), and the event lines |
| `rvfi_o` | I6 | one record per committed instruction, trapped ones included (`trap` = 1) |
| `fence_i_o` | — | one cycle when `FENCE.I` commits: invalidate an I-cache |
| `store_err_o`, `store_err_addr_o` | — | bus error while draining an already-committed store; imprecise by construction |
| `chk_*` out, `pma_i`, `pma_fault_i`, `pmp_allow_i` in | SPEC §11 | one query per data access, answered **combinationally in the same cycle** by checkers outside the core |
| `md_*` | — | RV64M outside the core: `md_start_o` in the instruction's first EX cycle, EX holds until `md_done_i`. Used only with `RV64M_EN` |
| `x_*` | I1 MXIF-1.0 | coprocessor port, tied off; offload happens at WB (R1.1) |

The CSR-side ports are closed by [`s1_csr`](s1_csr.md); that page maps each one.

**Reset state:** fetch starts at `RESET_PC` in M-mode; no request is presented during reset.

## Parameters

| Parameter | Default | Effect |
|---|---|---|
| `RESET_PC` | `BOOT_ADDR` | first fetch address |
| `MXIF_EN` | 0 | decode unknown encodings as MXIF candidates; with the MXIF port tied off they still trap as illegal |
| `RV64M_EN` | 0 | a multiplier/divider is attached to `md_*`. Clear: RV64M encodings are illegal |
| `ZICBO_EN` | 0 | something executes cache-block operations. Clear: Zicbom/Zicboz are illegal |

The two `_EN` defaults are 0 because that is what the ports have attached today.

## Behaviour

In order, single issue, **in-order completion**; WB is the only commit point
([ADR-0004](../adr/0004-in-order-completion.md)).

- **Forwarding** is resolved in ID (`s1_hazard`): an EX producer forwards from the EX/MEM register,
  an EX/MEM producer by value, and the register file bypasses a same-cycle write.
- **Branches** resolve in EX against fetch's BTFN prediction. A mispredict redirects fetch and blocks
  the wrong-path issue in ID: two cycles lost.
- **Traps, `MRET` and `FENCE.I`** redirect from WB and flush everything younger: three cycles.
- **CSR and SYSTEM instructions serialise**: one enters EX only when the pipeline behind it is empty.

### The flush into MEM is one cycle late, on purpose

MEM's `wb_valid` decides WB's `flush`, and a flush clears MEM: taken combinationally that is a loop.
`s1_core` breaks it by **registering** the flush on its way into MEM (`mem_flush_q`).

The consequence: in the cycle of the flush, MEM does not know yet, and can accept the instruction
that was behind the one that flushed. One cycle later it would present that instruction to WB as
complete. That instruction is on the wrong path. `s1_core` therefore does not show WB anything from
MEM in the cycle `mem_flush_q` is high:

```systemverilog
assign wb_valid = mem_wb_valid && !mem_flush_q;
```

`mem_flush_q` is a register, so this closes no loop. Without it, the instruction after every
trapping instruction retires once before the handler runs — which is what the architectural tests
found.

## Where this core departs from the SPEC

These are design decisions of this core, not defects. They are listed so a reader does not take the
SPEC as a description of it.

| SPEC | This core |
|---|---|
| §9 completion buffer, out-of-order completion | none; in-order completion, WB commits (ADR-0004) |
| §6, §19, INTERFACES I1: MXIF port | port present (R1.3), tied off: `x_issue_valid_o` = 0 |
| §10 CSR file inside the core | outside, at the `csr_*`/trap ports; `s1_cpu` binds the two |
| §10.2 external CSR port | present on `s1_csr_file`, tied off |
| §8.2 load-use penalty 1 | 2 cycles: there is no MEM→EX forward |
| §7.4 Zicbom/Zicboz | illegal (`ZICBO_EN = 0`) until something executes them |
| §2.1 RV64M | illegal (`RV64M_EN = 0`) until a multiplier/divider is attached |
| I6 `rvfi_csr_*` groups | not driven |
| §11 PMP on instruction fetch | `chk_ex_o` tied 0: fetch is checked only by the bus response |

## Exceptions and errors

Illegal instruction, `ECALL`, `EBREAK`, load and store access faults (PMA, PMP, and misalignment where
the region requires alignment or the access is an atomic), and instruction access faults. Interrupts
are taken in WB in place of a commit. `mtval` is the instruction bits, the pc (`EBREAK`) or the
faulting address. **Nothing raises an address-misaligned exception**: `IALIGN` is 16, and a
misaligned data access that is not allowed is an access fault (INTERFACES.md P3).

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean on Verilator 5.020, `-Wall` | `make lint` |
| Unit tests | each stage has its own; see the stage pages | `make test-unit` |
| Architectural tests (ACT4) | **170 / 170** through `s1_cpu`, with and without random memory stalls | `make act4` |
| Co-simulation vs Spike | testbench present, programs and generator not committed; not run | `verif/cosim/README.md` |
| Formal | not started | |

## Known limitations

- **Speculative loads.** A younger load can reach the bus behind an older instruction that will
  trap. For main memory that is harmless. A read of a non-idempotent region waits until it is the
  oldest instruction (`s1_mem`), but see the repeated-read note on [`s1_cpu`](s1_cpu.md).
- **No co-simulation result is claimed.** Architectural tests check results, not every retirement.
- **Timing is unmeasured.**

## Open questions

- ADR-0004 (in-order completion, MXIF port kept) is still marked *Proposed*. This core is built on
  it.
- `fetch_req`/`fetch_rsp` is used here as `s1_fetch` defines it; INTERFACES.md does not define it yet.
