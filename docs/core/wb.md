# WB: commit

**In one sentence:** WB is where an instruction becomes permanent — or traps instead.

![The write-back stage](../figures/core-07-wb.svg)

Module: [`s1_wb`](../modules/s1_wb.md). Source: `rtl/core/s1_wb.sv`.

WB has no register of its own and no clock: it is combinational. The instruction it works on sits
in the MEM/WB register, which belongs to `s1_mem`, and by the time it is shown to WB it is
complete. WB only has to decide what its arrival does.

## The decision

One instruction arrives per clock, in program order. WB asks, in this order:

| # | Question | If yes |
|---|---|---|
| 1 | Is an interrupt pending and enabled? | take the interrupt **instead of** this instruction. Nothing commits |
| 2 | Does the instruction carry an exception? | trap. Nothing commits |
| 3 | Is it `MRET`? | commit it, then continue at `mepc` |
| 4 | Is it `FENCE.I`? | commit it, then fetch what follows again |
| 5 | Otherwise | commit it |

## What "commit" does

All at once, in the clock the instruction is in WB:

1. **Register file.** `rd` is written with the result, unless `rd` is `x0`.
2. **CSR.** If it is a CSR instruction, the value EX computed is written now.
3. **Store buffer.** If it is a store, its entry is released: it may now go to memory.
4. **Counted.** `minstret` advances.
5. **Traced.** One record goes out on the RVFI port.

This is the only place in the core where architectural state changes. Everything the earlier
stages did was preparation.

## What a trap does

An instruction that traps does **none** of the five things above. Instead:

- WB sends the CSR block a *trap request*: the cause, the PC of the instruction, and the trap
  value.
- The CSR block saves them in `mcause`, `mepc` and `mtval`, updates `mstatus`, and answers with
  the handler address, in the same clock.
- WB **flushes** the pipeline: every younger instruction is squashed.
- WB **redirects** fetch to the handler.

Because nothing younger than the trapping instruction has changed any state, the handler sees the
machine exactly as it was just before that instruction. That is what *precise* means.

![A trap](../figures/core-27-chart-trap.svg)

## Interrupts are taken here too

An interrupt is not caused by any instruction, so the core is free to choose where to take it.
It takes it in WB, **in place of** the instruction that is there. That instruction does not
commit; `mepc` is set to its PC; and after the handler returns it is fetched and executed again.

Taking interrupts at the commit point means there is only one place in the core where control
flow can be diverted for a trap, and the rules above cover it.

The CSR block decides *whether* an interrupt is pending and enabled, and which one wins. WB only
sees `irq_valid_i` and the interrupt's number. See
[Traps, interrupts and CSRs](traps.md#interrupts).

## `MRET` and `FENCE.I`

Both commit normally and then flush, because the instructions fetched behind them are not the
ones that should run next:

- after `MRET`, execution continues at `mepc`;
- after `FENCE.I`, the program may have modified its own code, so what was fetched behind it is
  thrown away and fetched again. `fence_i_o` pulses for one clock so that an instruction cache,
  when there is one, can invalidate itself.

`MRET` is checked here once more. If the core is not in machine mode, `MRET` arrives as an
illegal-instruction exception and never reaches the "resume at `mepc`" path. WB does not rely on
an earlier stage for this, because returning from a trap is how privilege changes.

## Where the redirect goes

| WB did | Fetch continues at |
|---|---|
| took a trap or an interrupt | `trap_vec_i`, from the CSR block |
| committed `MRET` | `mepc_i`, from the CSR block |
| committed `FENCE.I` | the instruction's own `next_pc` |

## The one-clock detail in the flush

WB decides to flush by looking at the instruction MEM presents. A flush clears MEM. If that were
a direct connection it would be a loop of logic with no register in it. So `s1_core` registers
the flush on its way into MEM (`mem_flush_q`): MEM is cleared one clock after ID and EX.

In that one clock MEM may still present the instruction that was behind the one that flushed.
`s1_core` hides it from WB:

```systemverilog
assign wb_valid = mem_wb_valid && !mem_flush_q;
```

You can see this in the trap chart above: the instruction after the `ecall` reaches the WB column
one clock after the trap, in grey. It was there, and it did not commit.

## In the RTL

| Look for | It is |
|---|---|
| `take_irq` | an interrupt is taken this clock |
| `commit_ok` | an instruction is here and no interrupt replaces it |
| `commit` | it commits: `commit_ok` and no exception |
| `trap_now`, `is_mret`, `is_refetch` | the three reasons to flush |
| `flush_cause_o` | which of them, for the rest of the core |

```bash
make test-unit TB=tb_s1_wb
```

Reference page: [`s1_wb`](../modules/s1_wb.md). The decision that commit happens here, in order,
is recorded in [ADR-0004](../adr/0004-in-order-completion.md).
