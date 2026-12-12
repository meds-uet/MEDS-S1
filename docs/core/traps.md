# Traps, interrupts and CSRs

Everything on this page is about *privileged* behaviour: the control and status registers
(CSRs), and what the core does when an instruction cannot complete or when something outside the
program needs attention.

In the S1 core all of it lives in one block, `s1_csr`, that sits **beside** the pipeline.

![The CSR subsystem](../figures/core-08-csr.svg)

| Module | What it does | Page |
|---|---|---|
| `s1_csr` | connects the three below to the pipeline | [s1_csr](../modules/s1_csr.md) |
| `s1_csr_file` | holds the CSRs; checks each access | [s1_csr_file](../modules/s1_csr_file.md) |
| `s1_csr_legalize` | makes sure only legal values are stored | [s1_csr_legalize](../modules/s1_csr_legalize.md) |
| `s1_trap_unit` | enters and leaves traps; holds the privilege mode | [s1_trap_unit](../modules/s1_trap_unit.md) |
| `s1_irq_prio` | decides whether an interrupt is taken, and which | [s1_irq_prio](../modules/s1_irq_prio.md) |

This build runs in **machine mode** only. The list of CSRs is in the
[CSR reference](csr-reference.md).

## How a CSR instruction runs

A CSR instruction such as `csrrw t2, mscratch, t0` does two things: it reads the old value of the
CSR into a register, and it writes a new value to the CSR. In the pipeline those happen two
stages apart.

| Stage | What happens |
|---|---|
| **ID** | The instruction waits until every older instruction has committed |
| **EX** | **Read.** EX asks the CSR block for the value and whether the access is legal. It computes the value to write |
| **MEM** | Nothing |
| **WB** | **Write.** The instruction commits, and the new value is stored |

![A CSR instruction](../figures/core-26-chart-csr.svg)

Reading in EX and writing in WB would be wrong if another instruction could change the CSR in
between. None can: everything older has already committed, and a younger CSR instruction waits in
ID in its turn.

An access is **illegal**, and the instruction traps, when:

- the CSR does not exist in this build;
- the current privilege mode is lower than the CSR requires;
- the instruction would write a read-only CSR.

Some CSR fields accept only certain values. `mtvec`'s mode field, for example, can be Direct or
Vectored and nothing else. A write of anything else does not trap: `s1_csr_legalize` keeps the
field legal, as the RISC-V specification allows (*WARL*: write any, read legal).

## Exceptions

An **exception** is raised by an instruction that cannot complete. These are the ones this core
raises:

| Cause | `mcause` | Raised by | `mtval` |
|---|---|---|---|
| Instruction access fault | 1 | fetch: memory answered with an error | the address that failed |
| Illegal instruction | 2 | an encoding this build does not execute; a CSR access that is refused; `MRET` outside machine mode | the instruction bits |
| Breakpoint | 3 | `EBREAK` | the PC |
| Load access fault | 5 | MEM: the address is unmapped, not allowed, or misaligned where that is not permitted | the address |
| Store/AMO access fault | 7 | MEM: the same, for a store, `SC` or AMO | the address |
| Environment call from M-mode | 11 | `ECALL` | 0 |

The core never raises an address-*misaligned* exception. Instructions may start at any even
address (the C extension), misaligned loads and stores are performed in hardware, and where an
alignment is required and violated the core reports an access fault.

Wherever an exception is *detected* — fetch, EX or MEM — it is only *recorded* in the instruction
as it moves down the pipeline. The trap is taken when the instruction reaches WB. That way, if an
older instruction also traps, the older one wins, as it must.

## A trap, step by step

![A trap](../figures/core-27-chart-trap.svg)

Follow the `ecall` in the second row.

1. **Clocks 3 to 6.** `ecall` is a SYSTEM instruction, so it waits in ID until the instruction
   before it has committed.
2. **Clock 9.** `ecall` is in WB. It does not commit. WB sends a trap request to the CSR block.
   In the same clock the trap unit:
    - writes the PC of the `ecall` to `mepc`;
    - writes the cause to `mcause`, and the trap value to `mtval`;
    - in `mstatus`, copies `MIE` to `MPIE`, clears `MIE` (interrupts are now off), and saves the
      privilege mode in `MPP`;
    - answers with the handler address from `mtvec`.
3. **Clock 9, too.** WB flushes the pipeline. The three instructions fetched behind the `ecall`
   are squashed (grey rows).
4. **Clock 11.** The first instruction of the handler is fetched; it is in ID on clock 12, three
   clocks after the trap.
5. **The handler** reads `mepc`, adds 4 so that the return goes to the instruction *after* the
   `ecall`, and writes it back. (Each of those CSR instructions waits for the one before it.)
6. **Clock 24.** `mret` commits. The trap unit restores `MIE` from `MPIE` and the privilege mode
   from `MPP`, and answers with `mepc`. WB flushes again.
7. **Clock 26.** Execution resumes after the `ecall`.

!!! note "Where does a trap go?"
    To the address in `mtvec`. In *Direct* mode every trap goes to that one address. In
    *Vectored* mode exceptions still go there, but interrupt number *n* goes to `mtvec + 4 × n`,
    so each interrupt can have its own entry.

## Interrupts

An **interrupt** comes from outside the program. `s1_cpu` has three interrupt inputs, all
level-sensitive: the source keeps the line high until the software has dealt with it.

| Input | Interrupt | `mcause` code | Usually driven by |
|---|---|---|---|
| `irq_m_ext_i` | machine external | 11 | an interrupt controller (PLIC) |
| `irq_m_soft_i` | machine software | 3 | the CLINT's `msip` register |
| `irq_m_timer_i` | machine timer | 7 | the CLINT, when `mtime` ≥ `mtimecmp` |

The three lines appear as bits in the `mip` CSR. An interrupt is taken when **all** of these are
true:

- its bit is set in `mip` (it is pending);
- its bit is set in `mie` (the software has enabled it);
- `mstatus.MIE` is set (interrupts are enabled globally).

If more than one qualifies, external wins over software, and software over timer.

### Where it is taken

In WB, **in place of** the instruction that is there.

![An interrupt](../figures/core-28-chart-interrupt.svg)

1. **Clock 5.** The `sw` commits. One clock later it is written to the CLINT and raises the
   software interrupt line.
2. **Clock 9.** The interrupt is pending and enabled, and an instruction is in WB. WB takes the
   interrupt instead: that `addi` does **not** commit, and `mepc` is set to its PC. Everything
   else is exactly a trap: `mcause` is written (with its top bit set, to say "interrupt"),
   interrupts are disabled, the pipeline is flushed, fetch goes to the handler.
3. **The handler** clears the interrupt at its source, by writing 0 to `msip`. This matters: the
   line is a level. If the handler returned with it still high, the interrupt would be taken
   again at once.
4. `mret` waits in ID until that store has really reached the CLINT (clocks 13 to 21): it is a
   SYSTEM instruction, and it does not leave ID while the store buffer still holds anything.
5. **Clock 26.** Execution resumes at the `addi` that was interrupted. It runs now, for the first
   and only time.

An interrupt can only be taken on a clock when an instruction is in WB, because `mepc` needs a PC
to point at.

## Privilege

RISC-V defines machine (M), supervisor (S) and user (U) modes. This build has machine mode only,
so the core is always in M. The RTL carries user mode behind the parameter `U_MODE_PRESENT`,
which is off and not verified; there is no supervisor mode.

With only machine mode:

- `mstatus.MPP` always reads 3 (machine);
- `MRET` returns to machine mode;
- `SRET`, `DRET` and `SFENCE.VMA` are illegal instructions.

## In the RTL

The pipeline and the CSR block exchange only a handful of signals. If you are debugging a trap,
these are the ones to put in a waveform:

| Signal (in `s1_cpu`) | From → to | Meaning |
|---|---|---|
| `csr_addr`, `csr_we`, `csr_rdata`, `csr_illegal` | EX ↔ CSR block | the read, and whether it is legal |
| `csr_commit` | WB → CSR block | the write, when the instruction commits |
| `trap_req` | WB → CSR block | a trap is being taken now: cause, PC, value |
| `mret` | WB → CSR block | an `MRET` is committing |
| `trap_vec`, `mepc` | CSR block → WB | where to go |
| `irq_valid`, `irq_code` | CSR block → WB | an enabled interrupt is pending, and which |
| `priv` | CSR block → pipeline | the current privilege mode |

```bash
make test-unit TB=tb_s1_csr_file     # every CSR: reset, access rules, write masks
make test-unit TB=tb_s1_trap_unit
make test-unit TB=tb_s1_irq_prio
make act4 ACT4_FILTER=Sm             # the architectural tests for machine mode
```
