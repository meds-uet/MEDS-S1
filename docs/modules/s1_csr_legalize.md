# `s1_csr_legalize`

| | |
|---|---|
| **Status** | COMPLETE for the machine-mode build |
| **Owner** | @AbdurRahman020 |
| **Backup** | _(assign)_ |
| **Project** | T-03 (CSR file and trap architecture) |
| **Spec** | SPEC §10.2; RISC-V privileged specification (`mtvec`, `mstatus`) |
| **Source** | `rtl/core/csr/s1_csr_legalize.sv` |
| **Testbench** | tested through `verif/unit/tb_s1_csr_file.sv` |

## Purpose

A **WARL** field (*write any, read legal*) accepts any value software writes, but only ever holds a
legal one. `s1_csr_file` already handles reserved bits with a write mask. What is left is the few
fields whose legal set depends on the value written or on how the core was built, and those are
decided here — the one hand-written piece of CSR logic.

Only CSRs flagged `warl: true` in `core_csr.yaml` are routed through this module.

## Interface contract

| Signal | Dir | Meaning |
|---|---|---|
| `csr_addr_i` | in | which CSR is being written |
| `wdata_i` | in | the write data, already masked for reserved bits |
| `old_i` | in | the value the CSR holds now |
| `legal_wdata_o` | out | the value to store. Combinational |

## Parameters

| Parameter | Default | Effect |
|---|---|---|
| `U_MODE_PRESENT` | `0` | U is a legal `MPP`; `MPRV` is writable |
| `S_MODE_PRESENT` | `0` | S is a legal `MPP` |

## Behaviour

| Field | Rule | Why |
|---|---|---|
| `mtvec.MODE`, `stvec.MODE` | 0 (Direct) and 1 (Vectored) are stored. A reserved value (2, 3) keeps the MODE the register already has. **BASE is still written.** | the privileged spec leaves this to the implementation; this is the choice the reference model is configured with (`xtvec_mode: Xtvec_Ignore`) |
| `mstatus.MPP` | only a mode the build has. Anything else becomes the lowest mode present: U with U-mode, otherwise M | `MPP` must never name a mode `MRET` cannot return to. On a machine-mode-only build `MPP` therefore always reads `11` |
| `mstatus.MPRV` | forced to 0 without U-mode | `MPRV` is read-only zero when there is no mode below M |

Every other CSR passes through unchanged.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | every `warl` CSR is written with all-ones, all-zeros and 40 random values on both builds; `MPP` is swept over all four encodings | `verif/unit/tb_s1_csr_file.sv` |
| Mutation | all three rules above were broken on purpose; each is caught | |
| Architectural tests | `Sm` 27/27 (includes the `mtvec` and `mstatus` walk tests) | `make act4` |

## Known limitations

- `mtvec.BASE` has no alignment beyond 4 bytes in either mode. If a future build wants a coarser
  vectored alignment, it is a rule to add here and a line to change in `verif/ACT4/config/`.
- With U-mode, `mstatus.TW` is not implemented, so it is not legalised either.
