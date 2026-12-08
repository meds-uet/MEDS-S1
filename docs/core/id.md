# ID: decode

**In one sentence:** ID works out what the instruction is, collects the values of its source
registers, and decides whether it may go on to EX this clock.

![The decode stage](../figures/core-04-decode.svg)

Modules: [`s1_id`](../modules/s1_id.md), with [`s1_decode`](../modules/s1_decode.md) and
[`s1_hazard`](../modules/s1_hazard.md) inside it; it reads
[`s1_regfile`](../modules/s1_regfile.md). Source: `rtl/core/s1_id.sv`.

ID is the only stage that makes a *decision* about the flow of the pipeline. Every other stage
passes its instruction on as soon as the next one is ready. So when you want to know why the
pipeline waited, look here.

## 1. Decode

`s1_decode` is pure combinational logic: 32 instruction bits in, a `decoded_op_t` record out. The
record says everything the later stages need and nothing about *how* to find it:

- which registers the instruction reads and writes;
- the immediate, already sign-extended;
- what the ALU should do, and whether its second input is a register or the immediate;
- whether it is a load, a store, an atomic, a branch, a jump, a CSR instruction, or a SYSTEM
  instruction such as `ECALL` or `MRET`;
- whether it is **illegal**.

An instruction is illegal if its encoding is not RISC-V, *or if this build has nothing that
executes it*. Multiply and divide, and the cache-block operations, decode correctly but are marked
illegal because the release build has no multiplier and no cache: they trap instead of silently
doing nothing. `SRET`, `DRET` and `SFENCE.VMA` are illegal because there is no supervisor or debug
mode.

## 2. Find the operands

The register file holds the committed value of every register. But the instruction in ID may need
a value that an older instruction, still in the pipeline, has not written yet. `s1_hazard` looks
for that instruction, for `rs1` and for `rs2` separately:

| The youngest older instruction that writes the register is… | ID does this |
|---|---|
| nowhere in the pipeline | uses the register file |
| in MEM, and is not a load | copies its result out of the EX/MEM register |
| in EX, and is not a load | marks the operand `FWD_EXMEM`: EX will pick the value up one clock later |
| a load, `LR`, `SC` or AMO, in EX or MEM | **stalls**: the value does not exist yet |
| in MEM/WB, still waiting for its data | **stalls** |

`x0` is always zero and never causes any of this.

[Hazards and forwarding](hazards.md) shows each case on the pipeline, with charts.

!!! note "Why the register file is read one clock early"
    The register file is built from RAM blocks, and those answer one clock after they are given
    an address. So fetch supplies the register numbers of an instruction while it is entering
    IF/ID, and the values arrive just as ID needs them. A register written by WB in that same
    clock is bypassed inside `s1_regfile`, so ID never sees a stale value.

## 3. Decide whether to issue

The instruction moves into the ID/EX register when **all** of these hold:

- EX can take it (the ID/EX register is free, or is being emptied this clock);
- no operand is stalling;
- WB is not flushing the pipeline;
- EX is not reporting a mispredict (then the instruction in IF/ID is on the wrong path);
- if it is a CSR or SYSTEM instruction: **the pipeline ahead of it is empty**.

The last condition is called *serialising*. A CSR instruction, `ECALL`, `EBREAK`, `MRET`, `WFI`,
`FENCE` and `FENCE.I` wait in ID until EX, MEM, WB and the store buffer are all empty. It costs a
few clocks and it removes a whole class of problems: a CSR instruction reads the CSR in EX and
writes it in WB, and nothing older is left that could change it in between. The instructions
*behind* it are not held back; they wait in fetch while it occupies ID, and then follow as usual.

![A CSR instruction](../figures/core-26-chart-csr.svg)

## What ID hands to EX

The ID/EX register holds an `id_ex_t`:

| Field | Meaning |
|---|---|
| `op` | the decoded instruction (`decoded_op_t`) |
| `rs1_val`, `rs2_val` | the operand values ID found |
| `rs1_fwd`, `rs2_fwd` | `FWD_RF`: the value above is right. `FWD_EXMEM`: take the EX/MEM result instead |
| `pred_taken`, `compressed`, `instr_raw` | carried from IF |
| `exc`, `exccode`, `exctval` | a fetch exception, carried from IF |

## What ID does not do

- It does not compute branch targets or compare registers. That is EX.
- It does not know about privilege. An instruction that is illegal *in this mode* (for example a
  CSR that needs a higher privilege) is caught in EX, where the CSR block is asked.
- It does not raise exceptions itself. It marks the instruction illegal and EX turns that into an
  exception; the trap is taken in WB.

## In the RTL

| Look for | It is |
|---|---|
| `serialise`, `serial_stall` | this instruction must wait for an empty pipeline; and it is not empty yet |
| `load_use` | an operand is waiting for a load |
| `stall` | either of the two above |
| `advance` | the instruction enters ID/EX this clock |
| `ex_valid_q` | the ID/EX register holds an instruction |
| `downstream_busy_i` | something is still in EX/MEM, MEM/WB or the store buffer |

```bash
make test-unit TB=tb_s1_decode     # every encoding, against a reference decoder
make test-unit TB=tb_s1_hazard     # 600,000 random pipelines against a model
make test-unit TB=tb_s1_id         # the stage: flow, forwarding, stalls, serialisation
```

Reference pages: [`s1_id`](../modules/s1_id.md), [`s1_decode`](../modules/s1_decode.md),
[`s1_hazard`](../modules/s1_hazard.md), [`s1_regfile`](../modules/s1_regfile.md).
