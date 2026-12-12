# IF: fetch

**In one sentence:** IF keeps a program counter, reads instruction bytes from memory, cuts them
into instructions, and hands ID one instruction per clock.

![The fetch stage](../figures/core-03-fetch.svg)

Module: [`s1_fetch`](../modules/s1_fetch.md), with [`s1_rvc_expand`](../modules/s1_rvc_expand.md)
inside it. Source: `rtl/core/s1_fetch.sv`.

## Why fetch is more than "read memory at PC"

RISC-V instructions in this core are either 32 bits or, with the C extension, 16 bits. Memory is
read 8 bytes at a time. So one read can hold four 16-bit instructions, or two 32-bit ones, or a
mix, and a 32-bit instruction can start in one read and finish in the next. Fetch has to sort
that out and still deliver one instruction every clock.

## What it does, step by step

1. **Request.** Fetch asks memory for the 8-byte *beat* that contains the PC, over the `imem`
   port. One request is outstanding at a time.
2. **Split into parcels.** The response is cut into four 16-bit *parcels* and put in the
   **realign buffer**, which holds up to eight.
3. **Take the head.** If the two lowest bits of the first parcel are `11`, the instruction is 32
   bits and takes two parcels. Otherwise it is a compressed instruction and takes one.
4. **Expand.** A compressed instruction is translated to the 32-bit instruction it stands for
   (`s1_rvc_expand`). From here on the pipeline only ever sees 32-bit encodings.
5. **Predict.** If the instruction is a branch or a jump, fetch guesses whether it will be taken
   (see below).
6. **Deliver.** The instruction goes into the IF/ID register with its PC.

Because the buffer is filled ahead of need, a steady stream is one instruction per clock at any
alignment. A 32-bit instruction that straddles two beats is not a special case: it is simply two
parcels.

Fetch only asks for a new beat while the buffer has room for all four of its parcels. That rule
means the memory request never depends on whether ID is ready this clock, which keeps a long
logic path out of the design.

## What IF hands to ID

The IF/ID register holds a `fetch_rsp_t`:

| Field | Meaning |
|---|---|
| `pc` | address of the instruction |
| `instr` | the 32-bit instruction ID decodes; a compressed one is already expanded |
| `instr_raw` | the bits as they were fetched. Needed later for `mtval` and the trace |
| `compressed` | the next instruction is at `pc + 2`, not `pc + 4` |
| `pred_taken` | fetch has already gone to the branch target |
| `exc`, `exccode`, `exctval` | the fetch itself failed (see *When fetch fails*) |

Fetch also gives the register file the numbers of the two source registers one clock early
(`nxt_rs1_addr_o`, `nxt_rs2_addr_o`). The register file needs a clock to read, so by the time the
instruction is in IF/ID its operands are ready.

## Branch prediction: backward taken, forward not taken

The core does not know whether a branch is taken until EX. Waiting would cost two clocks on every
branch, so fetch guesses, with a rule that needs no memory at all (*BTFN*):

| Instruction | Prediction | Why |
|---|---|---|
| a branch that jumps **backward** | taken | it is almost always the bottom of a loop |
| a branch that jumps **forward** | not taken | |
| `JAL` | taken | it always jumps, and the target is in the instruction |
| `JALR` | none | the target is in a register; fetch cannot know it |

A predicted-taken instruction costs one clock: the prediction is made from the IF/ID register, so
the instruction after the branch has already been fetched and is thrown away. A wrong guess is
found in EX and costs two.

![A loop](../figures/core-25-chart-loop.svg)

## Being told to go somewhere else

Two stages can redirect fetch.

| From | When | How fast |
|---|---|---|
| **EX** (`ex_redirect`) | a branch was mispredicted, or a `JALR` | the new address goes into the memory request in the same clock. 2 clocks lost |
| **WB** (`retire_redirect`) | a trap, an interrupt, `MRET`, `FENCE.I` | registered: the request goes out on the next clock. The new instruction is in ID 3 clocks later |

On a redirect fetch empties its buffer and the IF/ID register. A request that is already on its
way cannot be recalled, so it is marked stale and its response is dropped when it arrives.

The redirect from WB is deliberately one clock slower. It is rare, and the extra clock lets the
privilege mode settle before the first instruction of a handler is requested.

## When fetch fails

If memory answers a request with an error, the instruction built from those bytes carries an
**instruction access fault** (`exc` = 1) down the pipeline. Nothing happens yet: the trap is taken
when that instruction reaches WB, like every other trap. After delivering it, fetch stops
requesting until it is redirected, because everything behind a faulting instruction is dead.

Fetch never raises an *address-misaligned* exception. With the C extension an instruction may
start at any even address, and the lowest bit of a jump target is always cleared.

## In the RTL

| Look for | It is |
|---|---|
| `pc_q`, `next_pc` | the next address to fetch, and where it goes after that |
| `buf_hw_q`, `win_hw` | the realign buffer, and the *window*: the buffer plus this clock's response |
| `load` | high on the clock an instruction enters IF/ID. This is the **IF** cell of a pipeline chart |
| `hold_q`, `hold_req_q` | a request that was presented but not accepted yet; it must not change |
| `hold_stale_q`, `outst_stale_q` | a request or a response that a redirect has made worthless |
| parameters `RESET_PC`, `FETCH_BUF_HW` | first address fetched; buffer size in parcels (8) |

Run its testbench on its own:

```bash
make test-unit TB=tb_s1_fetch
```

It checks every delivered instruction against a reference model and passes 369,828 checks.
The [module page](../modules/s1_fetch.md) has the port list, the handshake rules and the timing
of each redirect.
