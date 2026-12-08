# The S1 core at a glance

The S1 core is a 64-bit RISC-V processor with a classic five-stage pipeline. One instruction
enters per clock, each stage does one part of the work, and instructions leave in the order they
entered.

![The S1 pipeline](../figures/core-01-pipeline.svg)

## The five stages

| Stage | Module | What it does | Page |
|---|---|---|---|
| **IF** | `s1_fetch` | reads instructions from memory, expands compressed ones, predicts branches | [IF: fetch](if.md) |
| **ID** | `s1_id` | decodes, collects the operand values, and decides whether the instruction may move | [ID: decode](id.md) |
| **EX** | `s1_execute` | computes: ALU, branch outcome, memory address, the new value of a CSR | [EX: execute](ex.md) |
| **MEM** | `s1_mem` | checks and performs loads; buffers stores | [MEM: memory](mem.md) |
| **WB** | `s1_wb` | commits: the one place where registers, CSRs and memory really change | [WB: commit](wb.md) |

Two more pages cover what happens *between* the stages:
[Hazards and forwarding](hazards.md) and [Traps, interrupts and CSRs](traps.md).

## Four rules that hold everywhere

If you remember these, the rest of the core is easy to read.

1. **Each stage owns the register at its output.** There is no separate "IF/ID register" file: the
   IF/ID register is inside `s1_fetch`, ID/EX inside `s1_id`, and so on. WB has none; it is
   combinational.
2. **Stages talk with `valid` and `ready`.** A stage says `valid` when it has an instruction to
   hand over, and the next stage says `ready` when it can take it. The instruction moves on a
   clock where both are high. A stage that is not ready simply holds everything behind it.
3. **Nothing permanent happens before WB.** EX computes a CSR's new value but does not write it.
   MEM puts a store in a buffer but does not write memory. Only when the instruction reaches WB
   and commits do the register file, the CSRs and memory change. This is what makes traps
   *precise*: when an instruction traps, nothing younger than it has left a mark.
4. **Everything privileged is outside the pipeline.** The CSRs and the trap logic are a separate
   block, `s1_csr`, attached at ports. The pipeline asks it questions ("what is the value of this
   CSR?", "where does a trap go?") and tells it what committed.

## What costs time

In the best case one instruction commits every clock. These are the cases where clocks are lost.
Every number here is measured on the RTL; the link goes to the chart that shows it.

| Event | Clocks lost | Why | Chart |
|---|---|---|---|
| An instruction uses the result of the one before it | 0 | the value is forwarded | [forwarding](hazards.md#forwarding) |
| An instruction uses the value of the load before it | 2 | a load's data exists only when it reaches WB | [load-use](hazards.md#load-use) |
| A branch predicted taken, correctly | 1 | the prediction is made from the IF/ID register | [a loop](hazards.md#branches) |
| A mispredicted branch, or any `JALR` | 2 | the outcome is known in EX | [a mispredict](hazards.md#branches) |
| A CSR or SYSTEM instruction | it waits for the pipeline to empty | nothing older may still be in flight | [a CSR instruction](traps.md#how-a-csr-instruction-runs) |
| A trap, an interrupt or `MRET` | the handler's first instruction is in ID 3 clocks later | everything in the pipeline is discarded | [a trap](traps.md#a-trap-step-by-step) |

## How to read a pipeline chart

![Load-use](../figures/core-22-chart-loaduse.svg)

- Each **row** is one instruction, in the order it was fetched. Each **column** is one clock.
- A cell says which stage the instruction is in on that clock. Read a row left to right to follow
  one instruction; read a column top to bottom to see the whole pipeline at one moment.
- The same stage twice in a row means the instruction **waited** there.
- A grey row is an instruction that was fetched and then **squashed**: it never committed.
- **IF** is the clock in which fetch hands the instruction to the IF/ID register. An instruction
  that is waiting inside fetch's buffer is not drawn.

These charts are produced by the simulator. `docs/figures/pipeline/` has the programs, and
[its README](../figures/pipeline/README.md) explains how to add one.

## The core and its CSR block: `s1_cpu`

The pipeline alone is the module `s1_core`. The module a system instantiates is `s1_cpu`, which is
`s1_core` plus the CSR block, with the ports of units that do not exist yet tied off safely.

![s1_cpu](../figures/core-02-cpu.svg)

| | This build |
|---|---|
| **ISA** | `RV64IAC_Zicsr_Zifencei`, and that is exactly what the `misa` CSR reports |
| **Privilege** | machine mode only |
| **Misaligned loads and stores** | done in hardware; misaligned atomics fault |
| **Traps** | precise; `mtvec` Direct and Vectored |
| **Reset** | PC = `RESET_PC`, machine mode, interrupts disabled |

What is not there is made **safe rather than silent**. A multiply instruction, for example, is an
illegal instruction in this build: it traps. It does not quietly do nothing.

[Putting the core in a system](integration.md) describes the ports of `s1_cpu` and what must be
connected to them.

## Words used on these pages

| Word | Meaning here |
|---|---|
| **clock** | one cycle of `clk_i`; the unit of time in every chart |
| **pipeline register** | the flip-flops between two stages. IF/ID is the one between IF and ID |
| **commit**, **retire** | the instruction's effects become permanent. Happens in WB |
| **squash** | discard an instruction that is in the pipeline, as if it had never been fetched |
| **flush** | squash everything younger than the instruction in WB |
| **redirect** | tell fetch to continue from a different address |
| **stall** | hold an instruction in its stage for a clock |
| **forward**, **bypass** | hand a result to a later instruction before it has been written to the register file |
| **exception** | an instruction cannot complete: illegal instruction, access fault, `ECALL`, `EBREAK` |
| **interrupt** | something outside the program wants attention: the timer, software, a device |
| **trap** | what the core does about either: save the PC, jump to the handler |
| **CSR** | control and status register: `mstatus`, `mepc`, `mtvec`, … |
| **serialise** | make an instruction wait in ID until every older instruction has committed |
