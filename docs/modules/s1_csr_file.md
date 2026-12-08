# `s1_csr_file`

| | |
|---|---|
| **Status** | COMPLETE for the machine-mode build |
| **Owner** | @AbdurRahman020 |
| **Backup** | _(assign)_ |
| **Project** | T-03 (CSR file and trap architecture) |
| **Spec** | SPEC §10.2, Appendix C; RISC-V privileged specification (Sm 1.13) |
| **Source** | `rtl/core/csr/s1_csr_file.sv` — table: `rtl/core/defines/core_csr.yaml` → `gen/s1_csr_gen.py` → `rtl/generated/s1_csr_pkg.sv` |
| **Testbench** | `verif/unit/tb_s1_csr_file.sv` |

## Purpose

Holds the CSRs and decides whether an access to one is legal.

**The address decoder is generated, not hand-written** (SPEC §10.2). `core_csr.yaml` lists every CSR
with its address, privilege, write mask and reset value; `gen/s1_csr_gen.py` turns it into the
constant table `s1_csr_pkg::CSR_TABLE`; this module is a generic machine over that table.

> **To add a CSR:** add an entry to `core_csr.yaml`, run `make csr-gen`, commit both files.
> This module does not change. `make check` fails if the generated package is out of date.

The access rules and the reasoning behind each column are in
[`rtl/core/csr/csr_access_matrix.md`](../../rtl/core/csr/csr_access_matrix.md).

## Interface contract

| Signal | Dir | Meaning | Contract |
|---|---|---|---|
| `csr_addr_i`, `csr_we_i`, `priv_i` | in | **query** | which CSR, whether the instruction will write it, and the current mode |
| `csr_rdata_o` | out | the value | combinational. Zero when the access is illegal — never another CSR's value |
| `csr_illegal_o` | out | the access must trap | combinational |
| `commit_i` (`csr_upd_t`) | in | **commit**: `we`, `addr`, `wdata` | the software write. The caller commits only an access this module called legal |
| `hw_we_i`, `hw_addr_i`, `hw_wdata_i` `[N_HW]` | in | hardware writes | whole-register writes from the trap unit. They beat a software write to the same CSR on the same edge |
| `irq_m_ext_i`, `irq_m_timer_i`, `irq_m_soft_i` | in | interrupt lines | level. They *are* `mip.MEIP/MTIP/MSIP` |
| `instret_i` | in | an instruction retired | advances `minstret` |
| `mstatus_o` … `stvec_o` | out | current values | for the trap unit and the interrupt picker. Raw storage: read-only constant bits are not included |
| `ext_csr_*` | out/in | external CSR port | for coprocessor-owned CSRs (SPEC §10.2). No CSR is external yet |

**Latency:** the query is combinational; a commit takes effect at the next clock edge.

**An access is legal when** the address is in the table, the CSR exists on this build (its
`config_gate`), the mode is at least `min_priv`, the CSR is not debug-only, and it is not a write to
a read-only CSR. Note that `csrrs`/`csrrc` with `rs1 = x0` do not write, so they may read a read-only
CSR: the pipeline sets `csr_we_i` only when the instruction really writes.

## Parameters

| Parameter | Default | Effect |
|---|---|---|
| `U_MODE_PRESENT` | `0` | CSRs gated on U exist; `mstatus.UXL` reads 2 |
| `S_MODE_PRESENT` | `0` | CSRs gated on S exist; supervisor write masks apply |
| `PMP_REGIONS` | `0` | `0` makes the PMP-gated CSRs illegal |
| `HART_ID` | `0` | what `mhartid` reads |
| `MISA_EXT` | `MISA_I` | extension letters ORed into `misa` |
| `N_HW` | `4` | hardware write ports (trap entry writes four CSRs at once) |

## Behaviour

**Writes.** A software write changes only the bits in the CSR's `write_mask` (WPRI). CSRs flagged
`warl` then pass through [`s1_csr_legalize`](s1_csr_legalize.md), so a field can never hold an
illegal value. Everything else in the register is preserved.

**Three reads do not come from storage:**

| CSR | Reads | Why |
|---|---|---|
| `mhartid` | the `HART_ID` parameter | it is a property of the instance |
| `misa` | `MXL` from the table, letters from `MISA_EXT` | so `misa` cannot disagree with what was built |
| `mip` | `MEIP`, `MTIP`, `MSIP` are the interrupt lines | they are not writable state |

**Counters.** `mcycle` counts every clock and `minstret` every `instret_i`, unless the matching
`mcountinhibit` bit is set.

- A software write to a counter **wins** over that edge's increment: after `csrw minstret, x` the
  register holds `x`, not `x + 1`.
- `mcountinhibit` is read *before* the write to it on the same edge, so the instruction that sets
  `IR` is still counted and the one that clears it is not. This is what the reference model does.

**Storage** is flip-flops, not `meds_s1_sram`. CSRs are architectural registers, not a bulk memory:
trap entry writes four on one edge and EX reads combinationally, neither of which a one-cycle SRAM
can serve.

### The CSRs of the machine-mode build

88 are decoded. Everything else traps as an illegal instruction.

| CSR | Address | Behaviour |
|---|---|---|
| `mvendorid`, `marchid`, `mimpid`, `mconfigptr` | `0xF11`–`0xF13`, `0xF15` | read-only zero |
| `mhartid` | `0xF14` | read-only, `HART_ID` |
| `mstatus` | `0x300` | `MIE`, `MPIE` writable; `MPP` reads M; `MPRV` reads 0 |
| `misa` | `0x301` | read-only: RV64, letters `I`, `A`, `C`. Writes are ignored |
| `mie` | `0x304` | `MEIE`, `MTIE`, `MSIE` |
| `mtvec` | `0x305` | `BASE` and `MODE` (Direct, Vectored) |
| `mcountinhibit` | `0x320` | `CY` and `IR` |
| `mhpmevent3`–`31` | `0x323`–`0x33F` | read-only zero |
| `mscratch`, `mcause`, `mtval` | `0x340`, `0x342`, `0x343` | fully writable |
| `mepc` | `0x341` | bit 0 always zero (`IALIGN` = 16) |
| `mip` | `0x344` | the interrupt lines; nothing is writable |
| `mcycle`, `minstret` | `0xB00`, `0xB02` | counters |
| `mhpmcounter3`–`31` | `0xB03`–`0xB1F` | read-only zero |
| `meds_s1_version` | `0x7C0` | read-only platform version |

`medeleg`, `mideleg` and the supervisor CSRs exist only with S-mode; `mcounteren` and `menvcfg` only
with U-mode. The full table with every field is generated into the documentation site from
`core_csr.yaml`.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 71,665 checks on two builds (M, and M+U): legality of all 4096 addresses from each mode, reset values, masked and legalised writes to every CSR, counters, `mip`, write priority | `verif/unit/tb_s1_csr_file.sv` |
| Mutation | 15 of 15 non-equivalent planted bugs caught | |
| Architectural tests | covered through `s1_cpu`: `Sm` 27/27, `Zicsr` 6/6 | `make act4` |

## Known limitations

- **Read mux size.** The query compares the address against all 88 entries and muxes 64 bits from
  them, in EX. That is fine in simulation; it has not been through synthesis and may want a
  registered or two-level decode when timing is measured.
- **`mhpmcounter` / `mhpmevent` are read-only zero.** SPEC §12's event counters are not built.
- **U-mode fields are incomplete** (`mstatus.TW`, `mcounteren`, `menvcfg`): see [`s1_csr`](s1_csr.md).
- **External CSRs** are never emitted into the table by the generator, so the external port is
  wired but unused.
