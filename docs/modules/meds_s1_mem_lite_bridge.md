# `meds_s1_mem_lite_bridge`

| | |
|---|---|
| **Status** | COMPLETE |
| **Owner** | _(assign)_ |
| **Backup** | _(assign)_ |
| **Project** | T-04 (bus fabric) |
| **Spec** | INTERFACES.md §2 (I2 MEM-REQ), §3 (I4 AXI4-Lite) |
| **Source** | `rtl/fabric/meds_s1_mem_lite_bridge.sv` |
| **Testbench** | `verif/unit/tb_meds_s1_mem_lite_bridge.sv` |

## Purpose

The pipeline speaks MEM-REQ; every peripheral speaks AXI4-Lite. In the full SoC the caches and the
AXI4 backbone sit between the two. A build with no caches still has to reach its peripherals, and
this is the piece that lets it: **one MEM-REQ access in, one AXI4-Lite read or write out.**

It is what puts the CLINT on the core's data port in the ACT4 harness.

## Interface contract

| Signal | Dir | Protocol | Contract |
|---|---|---|---|
| `mem_req_valid_i`, `mem_req_ready_o`, `mem_req_i` | in/out/in | I2 | a request is accepted only when the bridge is idle |
| `mem_rsp_valid_o`, `mem_rsp_ready_i`, `mem_rsp_o` | out/in/out | I2 | held, unchanged, until taken. `id` is the request's `id` |
| `lite_req_o`, `lite_rsp_i` | out/in | I4 | AXI4-Lite master |

**One access at a time**, which is all I2 v1 allows.
**`valid` never depends on `ready`** on either side (R-C10).
**Errors:** any AXI response other than `OKAY` becomes `mem_rsp_o.err`.
**Data:** both sides are 64 bits wide with byte *A* on lane *A* mod 8, so data and strobes pass
straight through. `prot[0]` (privileged) is set for every mode above user.
**Reset state:** idle; no request on the bus, no response.

## Behaviour

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> ADDR: request accepted
    ADDR --> RESP: read: AR accepted<br/>write: AW and W both accepted
    RESP --> DONE: R or B received
    DONE --> IDLE: response taken
```

A write presents `AW` and `W` together and waits for each to be accepted **independently**, in
either order: a slave may take the address before the data or the data before the address. Each is
offered exactly once.

Latency is at least three cycles per access (accept, address, response), plus whatever the slave
adds. That is fine for peripheral registers; it is not a path for bulk data.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 108k checks against a slave model that delays every ready and every response at random and takes `AW`/`W` in either order: data, strobes, errors, one handshake per channel, response held until taken, nothing else accepted meanwhile, no hang | `verif/unit/tb_meds_s1_mem_lite_bridge.sv` |
| Mutation | 12 of 12 planted bugs caught | |
| Architectural tests | the CLINT is reached through it in `InterruptsSm` (8/8) | `make act4` |

## Known limitations

- **40-bit addresses.** The peripheral subtree is `LITE_AW` = 40 bits wide; higher address bits are
  dropped. A request above that range must be refused by the PMA check before it gets here.
- **No size on the bus.** AXI4-Lite has none; the strobes say which bytes are written. A peripheral
  that cares about access width must be protected by the PMA `widths` attribute.
