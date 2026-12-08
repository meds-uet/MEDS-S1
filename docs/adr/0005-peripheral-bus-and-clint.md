# ADR-0005 — Peripheral subtree: 64-bit AXI4-Lite, one struct bundle, single hart

| | |
|---|---|
| **Status** | Proposed |
| **Date** | 2026-12-08 |
| **Deciders** | _(tech lead to sign off)_ |
| **Reversibility** | Medium: every peripheral and the generator depend on it, but there are few of them yet |

## Context

`specs/INTERFACES.md` §3 and §4, `rtl/fabric/meds_s1_lite_pkg.sv`, the CLINT and the PLIC skeleton
all cite "ADR-0005". That record was never written. This is it, **written after the fact from what
those files already do**, so that the decision can be ratified, or changed, in one place.

Three things about the peripheral side of the SoC were settled in code:

1. how wide the AXI4-Lite data bus is;
2. what a peripheral's bus port looks like;
3. how many harts the CLINT and the PLIC serve.

The constraint that binds the first is the CLINT. `mtime` and `mtimecmp` are 64-bit registers, and
on RV64 the standard firmware (OpenSBI) reads and writes each of them with a single 8-byte access.

## Options considered

### 1. Data width

**A. 32 bits.** The usual width for AXI4-Lite, and what `specs/SCOPE_CONTRACT.md` §2.2 still says.
Every 64-bit register then needs two accesses. For `mtime` that is a read-high, read-low, re-read
sequence in every BSP, and a mistake in it fails once in 2³² ticks.

**B. 64 bits.** One access for a 64-bit register. Costs 32 more wires on a subtree that carries
almost no traffic. Peripherals whose registers are 32 bits must be kept from having to care.

### 2. The port of a peripheral

**A. One port per AXI signal**, or a SystemVerilog `interface`. Familiar. But the generator has to
wire every signal of every peripheral, a peripheral gains a port whenever the bus gains a signal,
and one implementation cannot be swapped for another without touching the wiring.

**B. Two packed structs**, request and response, declared once.

### 3. Harts

**A. Hart-indexed CLINT and PLIC**, as in the reference memory maps. Needed for a multi-hart
system; MEDS-S1 v1.0 has one hart.

**B. One hart, one machine-mode context.** No index to decode and none to verify.

## Decision

- **The peripheral subtree is AXI4-Lite with 64-bit data** and 40-bit addresses
  (`LITE_DW`, `LITE_AW` in `meds_s1_lite_pkg`).
- **Every AXI4-Lite slave has exactly two bus ports**, `lite_req_i` (`lite_req_t`) and `lite_rsp_o`
  (`lite_rsp_t`).
- **Every peripheral instantiates `meds_s1_lite_regif`** behind those ports and sees a plain
  register read/write interface. A peripheral with 32-bit registers sets `REG_DW = 32`; the
  adapter selects the byte lanes, in one place.
- **The CLINT and the PLIC are single-hart**: one `msip`, one `mtimecmp`, one `mtime`, one PLIC
  target context. A second context is added when a configuration needs it, not before.

## Consequences

**Good:**

- `mtime` and `mtimecmp` move in one access; stock firmware works unchanged.
- The AXI4-Lite protocol is implemented and verified once, in `meds_s1_lite_regif`, instead of
  once per peripheral.
- A peripheral, and the configuration port of an accelerator socket, present the same thing, so
  the generator wires both the same way.

**Bad:**

- 64-bit AXI4-Lite is unusual. Third-party AXI4-Lite peripherals are mostly 32-bit and will need a
  width adapter.
- A 4-byte access to a 64-bit register is legal on the bus; each peripheral has to say which
  widths it accepts (the CLINT accepts 4 and 8).
- Single-hart register maps are not the reference maps. Software written for a multi-hart CLINT
  works for hart 0 only because hart 0's registers are at the same offsets.

## What has to change if this is accepted

- `specs/SCOPE_CONTRACT.md` §2.2 says "32-bit AXI4-Lite peripheral subtree". It should say 64.

## What depends on it today

`meds_s1_lite_pkg`, `meds_s1_lite_regif`, `meds_s1_clint`, `meds_s1_mem_lite_bridge`, and the port
list of the `meds_s1_plic` skeleton.
