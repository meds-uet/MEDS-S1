# EX: execute

**In one sentence:** EX computes — the ALU result, whether a branch is taken, the address of a
load or store, the new value of a CSR — and changes nothing permanent.

![The execute stage](../figures/core-05-execute.svg)

Modules: [`s1_execute`](../modules/s1_execute.md), with [`s1_alu`](../modules/s1_alu.md) inside it.
Source: `rtl/core/s1_execute.sv`.

## 1. Pick the operands

ID has already found each operand, with one exception. If the instruction that produces the value
was itself in EX one clock ago, its result did not exist when ID looked. ID marked that operand
`FWD_EXMEM`, and EX now reads the value from **its own output register**, EX/MEM, where the
producer's result has just landed.

That is the whole of forwarding inside EX: one multiplexer per operand. `x0` reads as zero
whatever the selection says.

EX captures the operand values in the instruction's first clock in the stage. If EX then has to
hold the instruction, the producers ahead of it move on, and the captured values are what is used.

## 2. Compute

The ALU has two inputs:

| Input | Is |
|---|---|
| A | `rs1`, or the PC for `AUIPC` and `JAL` |
| B | `rs2`, or the immediate |

One adder does all the address arithmetic. For a load, a store and `JALR`, the decoder asks for
`rs1 + imm`, and that sum *is* the memory address or the jump target. For `LR`, `SC` and the AMOs
the immediate is zero, so the address is `rs1`. EX has no separate address adder.

What goes into the EX/MEM register as the instruction's `result`:

| Instruction | `result` |
|---|---|
| `JAL`, `JALR` | the return address: PC + 2 or PC + 4 |
| a CSR instruction | the **old** value of the CSR (it goes to `rd`) |
| everything else | the ALU output; for a load, store or atomic this is also the memory address |

## 3. Resolve branches

Fetch guessed. EX knows. A branch compares `rs1` with `rs2`; `JAL` and `JALR` always jump.

| Fetch predicted | EX finds | Result |
|---|---|---|
| taken | taken | nothing to do |
| not taken | not taken | nothing to do |
| taken | not taken | redirect fetch to the next instruction |
| not taken | taken | redirect fetch to the target |
| (`JALR`: no prediction) | always jumps | redirect fetch to the target |

A redirect (`ex_redirect_valid_o`) goes straight into fetch's memory request in the same clock,
and tells ID not to issue the instruction it is holding. Two clocks are lost.

![A mispredicted branch](../figures/core-24-chart-branch.svg)

The redirect is raised once, in the instruction's first clock in EX. A branch that then has to
wait must not restart fetch on every clock.

## 4. CSR instructions

EX sends the CSR's address to the CSR block and gets back, in the same clock, the current value
and whether the access is illegal (the CSR does not exist, the privilege is too low, or it is a
write to a read-only CSR).

It then works out what the instruction will write:

| Instruction | New value |
|---|---|
| `CSRRW`, `CSRRWI` | the source |
| `CSRRS`, `CSRRSI` | old value OR source |
| `CSRRC`, `CSRRCI` | old value AND NOT source |

The source is `rs1`, or the 5-bit immediate. Following the RISC-V rules, `CSRRS` and `CSRRC` with
a zero source do not write at all, which is what makes it legal to *read* a read-only CSR with
them.

**EX does not write the CSR.** The new value travels with the instruction and is written in WB,
when the instruction commits. That is safe because ID held this instruction back until every
older one had committed: nothing can write the CSR in between.

## 5. Exceptions

EX decides whether the instruction raises an exception. It checks in this order, and the first
that applies wins:

| Condition | Cause | `mtval` |
|---|---|---|
| the fetch failed (carried from IF) | instruction access fault | the address that failed |
| illegal encoding, or a CSR access the CSR block refuses | illegal instruction | the instruction bits as fetched |
| `MRET` outside machine mode; `SRET`, `DRET`, `SFENCE.VMA` | illegal instruction | the instruction bits |
| `ECALL` | environment call from the current mode | 0 |
| `EBREAK` | breakpoint | the PC |

An instruction with an exception does nothing else in EX: no redirect, no memory access, no CSR
write. EX only *records* the exception in the EX/MEM register. The trap is taken when the
instruction reaches WB, so that an older instruction that traps first is not overtaken.

## What EX hands to MEM

The EX/MEM register holds an `ex_mem_t`. The fields that matter most:

| Field | Meaning |
|---|---|
| `rd`, `rd_we`, `result` | what will be written to the register file |
| `is_load`, `is_store`, `amo_op`, `mem_size`, `mem_signed` | the memory access, if any |
| `mem_addr`, `mem_wdata` | its address and, for a store, the data |
| `csr_we`, `csr_addr`, `csr_wdata` | the CSR write to perform at commit |
| `next_pc` | where execution continues after this instruction |
| `sys_op` | `MRET`, `FENCE.I`, … for WB to act on |
| `exc`, `exccode`, `exctval` | the exception, if any |

## In the RTL

| Look for | It is |
|---|---|
| `first` | the instruction's first clock in EX |
| `fire` | the instruction enters EX/MEM this clock |
| `rs1_q`, `rs2_q` | the operand values captured in the first clock |
| `taken`, `mispredict` | the branch outcome, and whether fetch guessed wrong |
| `md_*` ports | where a multiplier/divider will attach. Unused in this build |

```bash
make test-unit TB=tb_s1_alu        # the ALU: the house-style example of a module and its test
make test-unit TB=tb_s1_execute    # 728,823 checks against an ISA model
```

Reference pages: [`s1_execute`](../modules/s1_execute.md), [`s1_alu`](../modules/s1_alu.md).
