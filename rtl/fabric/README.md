# `rtl/fabric/` — AXI4 fabric

## What lives here
Crossbar configuration, width up/downsizers, the address decoder, and the AXI4-Lite bridge.

## What does *not* live here
Peripheral IP (`rtl/peripherals/`), the accelerator socket (`rtl/socket/`).

## How to add something
The crossbar is generated from `configs/*.yaml`; hand-editing the decode is a bug. Change the YAML.

## What is here today

| File | Status | Is |
|---|---|---|
| `meds_s1_lite_pkg.sv` | COMPLETE | the AXI4-Lite bundle every peripheral uses: `lite_req_t`, `lite_rsp_t` (64-bit data; [ADR-0005](../../docs/adr/0005-peripheral-bus-and-clint.md), proposed) |
| `meds_s1_mem_lite_bridge.sv` | COMPLETE | the core's MEM-REQ data port to one AXI4-Lite master. [page](../../docs/modules/meds_s1_mem_lite_bridge.md) |

The AXI4 backbone, the crossbar and the address decoder are not written (T-04, R-04). Until they
are, a system reaches its peripherals through the bridge, as the ACT4 harness does.

## Catalogue projects that land here
T-04 crossbar and address decode

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
