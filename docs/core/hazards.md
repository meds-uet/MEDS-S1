# Hazards and forwarding

A pipeline works on several instructions at once. A **hazard** is any case where doing that would
give a different answer from running them one at a time. This page lists the hazards in the S1
core and what the core does about each.

Every chart here was produced by running the program on the RTL.

## Data hazards { #forwarding }

An instruction needs a register that an older instruction, still in the pipeline, has not written
yet.

![Where an operand comes from](../figures/core-09-forwarding.svg)

ID looks for the **youngest older instruction that writes the register**, for each of the two
source registers. Where that instruction is decides what happens.

### The result exists: forward it

If the producer is an ordinary instruction (an ALU operation, a jump's return address, a CSR
read), its result exists as soon as it leaves EX. The consumer gets it without waiting.

![Forwarding](../figures/core-21-chart-forward.svg)

Look at any two neighbouring rows. When the lower instruction is in EX, the upper one is in MEM:
its result is in the EX/MEM register, and EX reads it from there (path **1** in the figure). If
the two are one instruction further apart, the producer is in MEM while the consumer is in ID, and
ID copies the value (path **2**). Older than that, the value is in the register file (path **3**).

No clock is lost in any of the three cases.

### The result does not exist yet: wait { #load-use }

A load does not have its data until it has been through MEM. In this core the data becomes
available to other instructions only when the load reaches WB: there is no forwarding path out of
MEM. So an instruction that uses a loaded value waits in ID.

![Load-use](../figures/core-22-chart-loaduse.svg)

The `addi` that uses `t0` stays in ID for three clocks instead of one: **two clocks are lost**.
The instruction after it depends on that `addi`, not on the load, and follows at full speed.

The same wait applies behind `LR`, `SC` and the AMOs, which also get their result from memory.

!!! tip "For compiler writers and benchmark readers"
    Two clocks for load-use is one more than the textbook pipeline. It is the price of keeping
    the data cache's output off the path into EX, and it shows up in pointer-chasing code. The
    specification's target is one; see the [status page](../status.md).

## Memory hazards: a load after a store

A store does not reach memory until it has committed. A load right behind it, to the same
address, would read stale data from memory.

It does not, because every load looks in the store buffer first and takes each byte from the
youngest older store that wrote it.

![Store, then load](../figures/core-23-chart-storeload.svg)

The bottom strip shows requests on the data bus. There is one write, after the store commits, and
**no read**: the load got all eight bytes from the buffer. (The `addi` then waits two clocks,
which is load-use again.)

## Control hazards: branches { #branches }

Fetch has to choose the next instruction before it knows whether a branch is taken. It predicts:
backward branches and `JAL` taken, forward branches not taken. EX checks.

### A wrong prediction: two clocks

![A mispredicted branch](../figures/core-24-chart-branch.svg)

The `bnez` jumps forward, so it was predicted not taken, and it is taken. EX notices on clock 5
and redirects fetch in that same clock. The instruction behind the branch is in ID; it is never
issued. The target is fetched on clock 6.

Only **one** wrong-path instruction ever enters the pipeline, and it never gets past ID. Nothing
it would have done needs to be undone.

### A right prediction of "taken": one clock

![A loop](../figures/core-25-chart-loop.svg)

The first `bnez` jumps backward and is predicted taken. Fetch makes that prediction when the
branch is in the IF/ID register, one clock after fetching it, so one clock passes before the top
of the loop is fetched again. There is no redirect and nothing to squash.

The second time round the loop ends: the branch falls through, the prediction was wrong, and it
costs two clocks like any mispredict.

A correctly predicted *not taken* branch costs nothing.

## Hazards that are avoided by waiting

Some instructions change something that every other instruction might depend on: a CSR, the
privilege mode, the instructions in memory. Working out the exact dependence for each would be
complicated and easy to get wrong.

The core does not try. A CSR instruction, `ECALL`, `EBREAK`, `MRET`, `WFI`, `FENCE` and `FENCE.I`
wait in ID until every older instruction has committed and the store buffer is empty.

![A CSR instruction](../figures/core-26-chart-csr.svg)

`csrrw` stays in ID until the `li` before it has committed. The instructions behind it are not
held back by the rule; they simply cannot pass it, and follow as soon as it moves on. These
instructions are rare in real programs, so the clocks lost do not matter, and a whole family of
corner cases disappears.

## Summary

| Hazard | What the core does | Clocks lost |
|---|---|---|
| uses the result of the previous instruction | forwards from EX/MEM | 0 |
| uses the result of the one before that | ID copies it from EX/MEM | 0 |
| uses the result of a load, `LR`, `SC` or AMO | waits in ID until it commits | 2 behind a load |
| loads what an uncommitted store wrote | takes the bytes from the store buffer | 0 |
| branch predicted taken, correctly | fetch goes to the target one clock late | 1 |
| branch mispredicted, or any `JALR` | EX redirects fetch | 2 |
| CSR or SYSTEM instruction | waits for an empty pipeline | a few |
| trap, interrupt, `MRET`, `FENCE.I` | WB flushes and redirects | see [Traps](traps.md) |

## Try it yourself

The programs behind these charts are in `docs/figures/pipeline/`. Change one, or write your own,
and see what the pipeline does with it:

```bash
make pipeline-traces                              # run the programs on the RTL
python3 scripts/gen_pipeline_charts.py --text     # the charts, as text in your terminal
make figures                                      # the charts, as SVG
```

For example, `loaduse` prints:

```
  8000001c ld     t0,0(a0)            F D X M W . . . . .  commit
  80000020 addi   t1,t0,1             . F D D D X M W . .  commit
  80000024 addi   t2,t1,1             . . . . F D X M W .  commit
  80000028 li     t3,7                . . . . . F D X M W  commit
```
