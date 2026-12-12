# `s1_hazard`

| | |
|---|---|
| **Status** | COMPLETE — unit-verified, and ACT4-verified in the pipeline |
| **Owner** | Ayesha Anwar (@ayeshaanwaar05) |
| **Backup** | _(assign)_ |
| **Project** | T-02 (core backend) |
| **Spec** | SPEC §8.1 |
| **Source** | `rtl/core/s1_hazard.sv` |
| **Testbench** | `verif/unit/tb_s1_hazard.sv` |

## Purpose

For the instruction in ID, decides where each source operand comes from: **the register file, a
forward from an instruction still in the pipeline, or nowhere yet (stall).** It is purely
combinational and lives inside [`s1_id`](s1_id.md); it is a separate module so that the rule can be
tested exhaustively on its own.

![Forwarding and hazards](../figures/core-09-forwarding.svg)

## Interface contract

| Signal | Dir | Meaning |
|---|---|---|
| `rs1_i`, `rs2_i` | in | the two source registers of the instruction in ID |
| `rs1_re_i`, `rs2_re_i` | in | the instruction really reads that register |
| `ex_wr_i`, `ex_rd_i`, `ex_load_i` | in | the instruction in EX writes `rd`; and its value is not known until MEM (a load or atomic) |
| `mem_wr_i`, `mem_rd_i`, `mem_load_i` | in | the same for the instruction in EX/MEM |
| `wbp_wr_i`, `wbp_rd_i` | in | an instruction in MEM/WB that has not completed (a load waiting on the bus) |
| `from_ex_rs1_o`, `from_ex_rs2_o` | out | take the operand from EX's result |
| `from_mem_rs1_o`, `from_mem_rs2_o` | out | take the operand from the EX/MEM register |
| `stall_o` | out | an operand is not available yet |

## Behaviour

For each operand, the **youngest** older instruction that writes the same register decides:

| Youngest writer is | Then | Cost |
|---|---|---|
| in EX, an ALU result | `from_ex`: the consumer reads it from EX's own EX/MEM register in the next cycle | 0 cycles |
| in EX/MEM, an ALU result | `from_mem`: the value is already there | 0 cycles |
| in EX or EX/MEM, a load / LR / SC / AMO | `stall`: the value does not exist until MEM completes | 2 cycles from EX, 1 from EX/MEM |
| in MEM/WB, still waiting on the bus | `stall` | until it completes |
| none of these | the register file | — |

Anything older has reached WB, and [`s1_regfile`](s1_regfile.md) bypasses a write in the same cycle
and the one before, so the register file is always right for it.

`x0` never matches: a read of `x0` is zero whatever is in the pipeline.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 600,000 checks: random operand and writer combinations against a model that walks the writers youngest first | `verif/unit/tb_s1_hazard.sv` |
| Architectural tests | covered through `s1_cpu`: 170/170, including with random memory stalls, which is what moves instructions between these cases | `make act4 STALL=1` |

## Known limitations

- **Load-use costs two cycles, not one.** A load's value is forwarded only once it is in the
  register file's bypass, not from MEM directly. SPEC §8.2 asks for one. It is a performance
  difference, not a correctness one.
