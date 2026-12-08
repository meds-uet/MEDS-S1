# `s1_execute`

| | |
|---|---|
| **Status** | COMPLETE — unit-verified and ACT4-verified in the pipeline |
| **Owner** | Ayesha Anwar (@ayeshaanwaar05) |
| **Backup** | _(assign)_ |
| **Project** | T-02 (core backend: EX) |
| **Spec** | SPEC §6, §7.3, §8.1, §8.2, §10.2, §12 |
| **Source** | `rtl/core/s1_execute.sv` (uses [`s1_alu`](s1_alu.md)) |
| **Testbench** | `verif/unit/tb_s1_execute.sv` |

## Purpose

The EX stage. It picks the operand values, runs the ALU, resolves branches and redirects fetch on a
mispredict, forms load/store addresses, computes the new value of a CSR, and decides whether the
instruction raises an exception. The result goes into the **EX/MEM register, which this module
owns**.

EX changes no architectural state. A CSR write is computed here and committed two stages later, in
WB.

![The execute stage](../figures/core-05-execute.svg)

## Interface contract

| Signal | Dir | Type | Contract |
|---|---|---|---|
| `clk_i`, `rst_ni` | in | | single clock; async assert, sync de-assert |
| `flush_i` | in | 1 | retire flush. Kills the instruction in EX and clears EX/MEM; no redirect and no CSR query that cycle |
| `priv_i` | in | `priv_lvl_e` | current privilege; selects the `ECALL` cause and whether `MRET` is legal |
| `ex_valid_i` / `ex_ready_o`, `ex_i` | in / out / in | `id_ex_t` | ID/EX. ID holds `ex_i` stable until `ready` (R-C10) |
| `csr_addr_o`, `csr_re_o`, `csr_we_o` | out | 12, 1, 1 | side-effect-free query of the CSR file. `we` follows Zicsr: no write for `CSRRS`/`CSRRC` with `rs1`/uimm = 0; `re` is clear for `CSRRW` with `rd = x0` |
| `csr_rdata_i`, `csr_illegal_i` | in | `XLEN`, 1 | the value, and whether the access must trap. Same cycle |
| `ex_redirect_valid_o`, `ex_redirect_pc_o` | out | 1, `XLEN` | mispredict: fetch restarts at this pc, and ID does not issue the instruction it holds |
| `mem_valid_o` / `mem_ready_i`, `mem_o` | out / in / out | `ex_mem_t` | the EX/MEM register |
| `md_start_o`, `md_op_o`, `md_a_o`, `md_b_o`, `md_flush_o` | out | | to a multiplier/divider outside the core: `start` in the instruction's first EX cycle |
| `md_done_i`, `md_result_i` | in | | EX holds the instruction until `done`; the answer becomes EX's result. Never used while `RV64M_EN = 0` |
| `perf_br_taken_o`, `perf_br_mispredict_o`, `perf_muldiv_stall_o` | out | 1 | event pulses (SPEC §12) |

**What EX assumes of ID:**

- **The forwarding selects are right for the instruction's *first* EX cycle.** Producers ahead keep
  moving while EX stalls, so EX captures the operand values in that cycle and reuses them. The hazard
  unit never has to re-select for an instruction already in EX.
- **A CSR instruction reaches EX only when everything older has retired** (serialisation, SPEC
  §8.2). EX reads the CSR; without this the read could miss an older write that has not committed.

**What EX assumes of the decoder:** every memory address and the `JALR` target is the ALU result
`rs1 + imm`. Loads, stores, `JALR`, and LR/SC/AMO (with `imm = 0`) must arrive as `ALU_ADD` with
`op2_is_imm`. EX has no address adder of its own. `tb_s1_decode` checks this contract.

**Latency:** one instruction per cycle into EX/MEM. The redirect is combinational in the first EX
cycle, which together with `s1_fetch` gives the mispredict penalty of 2.

**Backpressure:** EX stalls when EX/MEM is full and `mem_ready_i` is low, or while a multiply/divide
is running.

## Behaviour

**Operands.** Each of `rs1`, `rs2` is either the value ID resolved (`FWD_RF`: from the register file
or bypassed from EX/MEM) or `FWD_EXMEM`: the result of the instruction one ahead, which did not exist
when ID ran, so EX reads it from its own EX/MEM register now. `x0` reads zero whatever the select
says.

**ALU.** Operand A is `rs1`, or the pc for `AUIPC`/`JAL`. Operand B is `rs2`, or the immediate.
Branches always compare `rs1` with `rs2`.

**Result written to EX/MEM:**

| Instruction | `result` |
|---|---|
| `JAL`, `JALR` | the link address: pc + 2 or pc + 4 |
| a CSR instruction | the CSR's old value |
| a multiply/divide | the unit's answer |
| everything else | the ALU result (for a load, store or atomic this is also `mem_addr`) |

**Branch resolution.** Fetch predicts backward branches and `JAL` taken, everything else not taken
(BTFN). EX knows the truth:

| Fetch predicted | Correct when |
|---|---|
| taken (went to pc + imm) | the branch or `JAL` is taken |
| not taken (went to pc + len) | it is not taken |

`JALR` is never predicted, so it always redirects. The redirect fires **once**, in the first EX
cycle, even if the instruction then waits: a stalled branch must not restart fetch every cycle.

**CSR read-modify-write.** `CSRRW` writes the source, `CSRRS` writes `old | src`, `CSRRC` writes
`old & ~src`, where the source is `rs1` or the zero-extended 5-bit immediate. The new value travels
with the instruction to WB.

## Exceptions and errors

In priority order. The first that applies wins.

| Condition | Cause | `mtval` |
|---|---|---|
| a fetch exception carried in `ex_i` | as given | as given |
| illegal encoding, an MXIF candidate (no coprocessor), or a CSR access the CSR file refuses | illegal instruction | the instruction as fetched (the 16-bit parcel for a compressed one) |
| `MRET` below machine mode; `SRET`, `DRET`, `SFENCE.VMA` | illegal instruction | the instruction as fetched |
| `ECALL` | environment call from the current mode | 0 |
| `EBREAK` | breakpoint | the pc |

An instruction with an exception has **no side effects in EX**: no redirect, no multiply/divide, no
memory fields and no CSR write in EX/MEM. The trap is taken in WB.

No instruction-address-misaligned exception can occur: with C present, branch and `JAL` offsets are
even and `JALR` clears bit 0.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 728,823 checks. Stimulus is a reference decoder (`verif/common/rv64_golden.svh`), so EX is tested against what a correct decoder produces, not against `s1_decode`; expected results come from an ISA model keyed on the mnemonic. Every mnemonic × 64 corner operands, degenerate predictions, CSR intents and faults, exception priority, a stall across a long divide, and a random soak with back-pressure and flushes | `verif/unit/tb_s1_execute.sv` |
| Architectural tests | covered through `s1_cpu`: 170/170 | `make act4` |
| Formal | none | |

## Known limitations

- **Cache-block operations have no consumer.** `decoded_op_t.cbo_op` is carried but nothing acts on
  it; the core makes those encodings illegal (`ZICBO_EN = 0`) so they cannot retire as no-ops.
- **Two 64-bit adders besides the ALU** (`pc + len`, `pc + imm`) sit on the branch-resolution path.
  Unmeasured.
- **A predicted `JALR` cannot be verified** from `pred_taken` alone. It does not matter for BTFN,
  which never predicts one; a swappable predictor would need a predicted-target field.
