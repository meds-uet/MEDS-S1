# `s1_csr`

| | |
|---|---|
| **Status** | COMPLETE for the machine-mode build |
| **Owner** | _(assign)_ — integration of T-03's modules (@AbdurRahman020) onto `s1_core`'s ports |
| **Backup** | _(assign)_ |
| **Project** | T-03 (CSR file and trap architecture) |
| **Spec** | SPEC §10; INTERFACES.md §6 (I7) |
| **Source** | `rtl/core/csr/s1_csr.sv` |
| **Testbench** | none of its own: it is wiring. Its three parts have unit testbenches, and the whole is verified by ACT4 through `s1_cpu` |

## Purpose

The CSR and trap subsystem: everything privileged that the pipeline keeps outside itself.
`s1_core` declares a set of ports for it and knows nothing about what is behind them. This module is
what is behind them:

| Instance | Module | Does |
|---|---|---|
| `u_csr_file` | [`s1_csr_file`](s1_csr_file.md) | the CSRs: storage, access checks, counters |
| `u_trap_unit` | [`s1_trap_unit`](s1_trap_unit.md) | trap entry, `MRET`, the current privilege mode |
| `u_irq_prio` | [`s1_irq_prio`](s1_irq_prio.md) | which pending interrupt is taken |

It has no logic of its own beyond selecting the privilege that loads and stores run at.

![The CSR subsystem](../figures/core-08-csr.svg)

## Interface contract

The left column is the port on `s1_core`; this module has the same ports with the direction
reversed.

| `s1_core` port | Here | Contract |
|---|---|---|
| `csr_addr_o`, `csr_re_o`, `csr_we_o` | in | **Query**, from EX. Side-effect free. `csr_we` says the instruction will write, which decides whether a read-only CSR is a legal target |
| `csr_rdata_i`, `csr_illegal_i` | out | answered **in the same cycle**. An illegal access reads zero |
| `csr_commit_o` (`csr_upd_t`) | in | **Commit**, from WB: the only software write. Never speculative |
| `trap_req_o` (`trap_req_t`), `mret_o` | in | a trap or `MRET` is retiring this cycle |
| `trap_vec_i` | out | where a trap goes. Valid in the cycle `trap_req.valid` is high; may depend on it (vectored interrupts) |
| `mepc_i` | out | where an `MRET` goes |
| `priv_i` | out | current privilege mode |
| `priv_data_i` | out | privilege for loads and stores: `mstatus.MPP` when `MPRV` is set, otherwise `priv` |
| `irq_valid_i`, `irq_code_i` | out | an enabled interrupt is pending, and which one. WB takes it in place of a commit |
| `instret_o` | in | one instruction retired; advances `minstret` |
| — | `irq_m_ext_i`, `irq_m_timer_i`, `irq_m_soft_i` | the three machine interrupt lines (I7): level-sensitive, from the PLIC and the CLINT |

**Why two ports for one CSR access.** A CSR instruction reads in EX and writes in WB, two cycles
apart. That is safe because `s1_id` *serialises* CSR instructions: one enters EX only when everything
older has retired, so no instruction can write a CSR between the two. The value EX read is still the
value when WB writes. Younger instructions follow right behind it; a younger CSR instruction waits
in ID in its turn.

**No combinational loop.** `irq_valid` depends only on registers and the interrupt lines.
`trap_vec` depends on `trap_req`, which WB derives from `irq_valid` and the instruction in MEM/WB.
Nothing here feeds back into `trap_req` in the same cycle.

**Reset state:** machine mode, interrupts disabled (`mstatus.MIE = 0`), `mtvec = 0`.

## Parameters

| Parameter | Default | Effect |
|---|---|---|
| `U_MODE_PRESENT` | `0` | user mode exists: `MPP` may be U, `MPRV` is writable, `mstatus.UXL` reads 2 |
| `S_MODE_PRESENT` | `0` | supervisor CSRs and delegation exist. No build sets this yet |
| `HART_ID` | `0` | value of `mhartid` |
| `MISA_EXT` | `MISA_I` | the extension letters `misa` reports. `s1_cpu` derives it from what it built |

## Behaviour

The behaviour is that of the three modules; their pages describe it. Two things belong to the
connection between them:

- **A trap and a CSR write never collide.** WB commits one instruction per cycle; an instruction
  that traps does not commit its CSR write, and an interrupt is taken *instead of* a commit. So the
  trap unit's four hardware writes and a software write to the same CSR cannot be asked for in the
  same cycle by the pipeline. The CSR file still gives the hardware write priority.
- **`sret` is tied off.** The core decodes `SRET` as illegal, so the trap unit never sees one.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | through its parts: `tb_s1_csr_file` (71,665 checks), `tb_s1_trap_unit` (36,502), `tb_s1_irq_prio` (10,485,774) | `verif/unit/` |
| Architectural tests | **all pass**: `Sm` 27/27, `InterruptsSm` 8/8, `Exceptions` 7/7, `Zicsr` 6/6 | `make act4` |

## Known limitations

- **Machine mode only is verified.** `U_MODE_PRESENT = 1` is unit-tested in the CSR file and the trap
  unit but no architectural test runs with it, and `mstatus.TW`, `mcounteren` and `menvcfg` are not
  implemented for it. Treat U-mode as not supported until an ACT4 configuration with U passes.
- **A CSR write does not flush the instructions behind it.** They are already in the pipeline when
  it commits. In this build no CSR that software can write changes how an ordinary instruction
  executes, so nothing is affected. With user mode that stops being true: a load right behind a
  write to `mstatus.MPRV` would run with the old privilege. Whoever turns `U_MODE_PRESENT` on has to
  flush after such a write.
- **No external CSR port yet** (SPEC §10.2). The CSR file has the port; it is tied off here because no
  coprocessor is attached.
- **`mhpmcounter3–31` read zero.** The event lines leave `s1_core` and stop at `s1_cpu` (SPEC §12).
