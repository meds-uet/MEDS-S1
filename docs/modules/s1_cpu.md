# `s1_cpu`

| | |
|---|---|
| **Status** | COMPLETE for the machine-mode build — 170 of 170 architectural tests pass |
| **Owner** | _(assign)_ |
| **Backup** | _(assign)_ |
| **Project** | T-02 (core backend) with T-03 (CSR and traps) |
| **Spec** | SPEC Part II; INTERFACES.md §2 (I2), §5 (I6), §6 (I7) |
| **Source** | `rtl/core/s1_cpu.sv` |
| **Testbench** | `verif/ACT4/tb/tb_meds_s1_act.sv` — run by `make act4` |

## Purpose

**The module an SoC instantiates.** It is two blocks and their wiring:

| Instance | Module | Is |
|---|---|---|
| `u_core` | [`s1_core`](s1_core.md) | the five-stage pipeline: IF, ID, EX, MEM, WB |
| `u_csr` | [`s1_csr`](s1_csr.md) | the CSR file, the trap unit and the interrupt picker |

`s1_core` keeps everything privileged behind ports, so the pipeline can be read and tested on its
own. This module closes those ports, and ties off the ports of units this build does not have.

![s1_cpu](../figures/core-02-cpu.svg)

## What this build is

| | |
|---|---|
| **ISA** | `RV64IAC_Zicsr_Zifencei` — and that is exactly what `misa` reports |
| **Privilege** | machine mode only |
| **Misaligned loads/stores** | performed in hardware (Zicclsm); misaligned atomics fault |
| **Traps** | precise; `mtvec` Direct and Vectored |
| **Interrupts** | machine external, timer and software |
| **Reset** | PC = `RESET_PC`, machine mode, interrupts disabled |

And what it is not, each made **safe rather than silent**:

| Not there | So |
|---|---|
| multiplier / divider (RV64M) | `RV64M_EN = 0`: the encodings are illegal. Decoding them with nothing on the `md_*` port would stall EX for ever |
| anything that executes cache-block operations | `ZICBO_EN = 0`: Zicbom/Zicboz are illegal. Retiring `CBO.ZERO` as a no-op would leave memory unzeroed and say nothing |
| PMP | every access is permitted, which is the behaviour of a hart with zero PMP entries |
| coprocessor | the MXIF port is tied off; `x_issue_valid` is never raised |
| user mode | off (`U_MODE_PRESENT = 0`). The RTL carries it behind the parameter; it is not verified |
| caches | none. `imem` and `dmem` are plain I2 ports; what answers them is the SoC's business |

`misa` is computed from the same constants that enable each of these, so it cannot claim an
extension the build refuses to execute.

## Interface contract

| Port group | Dir | Protocol | Contract |
|---|---|---|---|
| `clk_i`, `rst_ni` | in | | one clock; asynchronous assert, synchronous de-assert, active low |
| `imem_*` | out/in | I2 MEM-REQ | instruction fetch. Reads only, a whole 8-byte beat at a time, one request outstanding. `rsp.err` becomes an instruction access fault |
| `dmem_*` | out/in | I2 MEM-REQ | loads and stores. One request outstanding. `rsp.err` on a read becomes a load access fault; on a write it is reported on `store_err_o`, because the store has already retired |
| `chk_addr_o`, `chk_size_o`, `chk_rd_o`, `chk_wr_o`, `chk_priv_o` | out | | the data access in MEM this cycle |
| `pma_i`, `pma_fault_i` | in | | the physical-memory attributes of that address, and whether it is unmapped or the width is not allowed. **Combinational, same cycle.** This is how a store to a bad address faults *before* it enters the store buffer |
| `irq_m_ext_i`, `irq_m_timer_i`, `irq_m_soft_i` | in | I7 | level-sensitive machine interrupts: PLIC, CLINT `mtip`, CLINT `msip` |
| `fence_i_o` | out | | a `FENCE.I` retired: flush any instruction cache |
| `store_err_o`, `store_err_addr_o` | out | | a committed store got a bus error while draining |
| `rvfi_o` | out | I6 RVFI | one record per retired instruction, trapped ones included |

**The PMA query is the SoC's half of memory protection.** The CPU asks "what is at this address?";
the SoC answers from its memory map (in the full platform, generated from `soc.yaml`, SPEC §11).
An unmapped address must answer `pma_fault_i = 1`, or a store to it will be buffered and fail later,
imprecisely.

## Parameters

| Parameter | Default | Effect |
|---|---|---|
| `RESET_PC` | `BOOT_ADDR` (`0x1000`) | first fetch address |
| `HART_ID` | `0` | `mhartid` |
| `U_MODE_PRESENT` | `0` | build user mode. Not verified; leave it off |

`RV64M_EN` and `ZICBO_EN` are local constants, not parameters, because they must match what is
attached inside this module. Whoever attaches a multiplier/divider sets `RV64M_EN` in the same
change.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Architectural tests (ACT4) | **170 / 170**, and again with random back-pressure on both memory ports | `make act4`, `make act4 STALL=1` |

| Suite | Tests | Checks |
|---|---:|---|
| `I` | 51 | every RV64I instruction |
| `Zca` | 32 | every compressed instruction |
| `Sm` | 27 | machine-mode CSRs: access, read-only, write masks, `MRET`, `WFI` |
| `Zaamo` | 18 | atomic memory operations |
| `Zicclsm` | 16 | misaligned loads and stores |
| `InterruptsSm` | 8 | timer, software and external interrupts, priority, vectoring |
| `Exceptions` | 7 | illegal instruction, breakpoint, `ECALL`, access faults, atomic faults |
| `Zicsr` | 6 | the six CSR instructions |
| `Zalrsc` | 4 | load-reserved / store-conditional |
| `Zifencei` | 1 | `FENCE.I` |

See [`verif/ACT4/README.md`](../../verif/ACT4/README.md).

## Known limitations

- **Not synthesised.** Nothing here has met a timing report; the long paths noted on the
  [`s1_fetch`](s1_fetch.md) and [`s1_csr_file`](s1_csr_file.md) pages are unmeasured.
- **No co-simulation yet.** ACT4 checks architectural results, not every retired instruction against
  a reference trace. `verif/cosim/` has the testbench for that; it is not wired up (R-05).
- **A non-idempotent read can be repeated.** If an interrupt is taken on an instruction whose device
  read has already happened, the read happens again after the handler returns. The CLINT has no
  read side effects, so nothing built today is affected; a UART receive register would be.
