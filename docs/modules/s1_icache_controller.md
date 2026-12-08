# `s1_icache_controller`

| | |
|---|---|
| **Status** | WIP — unit-verified; not attached to the core |
| **Owner** | @MuhammadUsman0001 |
| **Backup** | _(assign)_ |
| **Project** | R-03 (caches, Zicbom and the SRAM wrapper) |
| **Spec** | SPEC §15 |
| **Source** | `rtl/cache/s1_icache_controller.sv` |
| **Testbench** | `verif/unit/tb_s1_icache_controller.sv` |

## Purpose

The control half of the instruction cache: a state machine that drives the passive
[`s1_icache_datapath`](s1_icache_datapath.md), asks memory for a line on a miss, and hands the
fetched instruction back. It is instantiated only by [`s1_icache`](s1_icache.md), whose page has the
cache's overall contract and the list of what stands between it and the core.

## Interface contract

| Signal | Dir | Meaning | Contract |
|---|---|---|---|
| `req_valid_i`, `req_addr_i` | in | fetch request | must be held from IDLE until `rsp_valid_o`. There is no `ready`: a request made while busy is ignored |
| `rsp_valid_o`, `rsp_data_o` | out | the instruction | one cycle, in `HIT` |
| `rsp_error_o` | out | fetch fault | tied low |
| `hit_i`, `hit_way_i`, `lru_way_i`, `dp_data_i` | in | from the datapath | valid in `LOOKUP` |
| `refill_sel_o`, `refill_addr_o`, `refill_we_o`, `refill_valid_o`, `refill_way_sel_o` | out | to the datapath | `refill_addr_o` is line-aligned |
| `mem_req_o`, `mem_addr_o`, `mem_valid_i` | out/in | refill | `mem_req_o` is held through `MISS` until `mem_valid_i`. The line data goes straight to the datapath, not through here |

## Behaviour

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> LOOKUP: req_valid
    LOOKUP --> HIT: hit
    LOOKUP --> MISS: miss
    HIT --> IDLE: response given
    MISS --> REFILL: mem_valid
    REFILL --> WAIT: line written
    WAIT --> LOOKUP: read it back
```

- A hit takes three cycles from the request; a miss adds the memory latency and three more.
- The victim way is latched in `LOOKUP`. The datapath's `lru_way_o` changes while a refill is being
  written, so using it directly would form a combinational loop.
- `hit_way_i` is not used by the FSM; a simulation assertion checks it is one-hot on a hit.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 27 checks: reset, hit path, miss and refill, the latched victim way | `verif/unit/tb_s1_icache_controller.sv` |

## Known limitations

See [`s1_icache`](s1_icache.md): no request handshake, three cycles per hit, no fault path.
