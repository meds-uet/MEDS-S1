# `s1_dcache_basic`

| | |
|---|---|
| **Status** | WIP — unit-verified; **not attached to the core** |
| **Owner** | Faisal Habib (FYDP Group 34) |
| **Backup** | Fahad Ali, Abdullah Rasheed Butt |
| **Project** | R-03 |
| **Spec** | SPEC §15, §17; INTERFACES.md §2 (I2 MEM-REQ), §8 (SRAM) |
| **Source** | `rtl/cache/s1_dcache_basic.sv` |
| **Testbench** | `verif/unit/tb_s1_dcache_basic.sv` (tests in `verif/unit/s1_dcache_basic/`) |

## Purpose

The data cache: blocking, 2-way, 64-byte lines, write-back and write-allocate. It sits between the
LSU and memory.

## Interface contract

Both sides are I2 MEM-REQ (`s1_pkg::mem_req_t` / `mem_rsp_t`), 64-bit data.

| Signal | Dir | Meaning |
|---|---|---|
| `lsu_req_valid_i` / `lsu_req_ready_o` / `lsu_req_i` | in / out / in | load or store from the LSU |
| `lsu_rsp_valid_o` / `lsu_rsp_ready_i` / `lsu_rsp_o` | out / in / out | response: the 64-bit word, `id` of the request, `err` |
| `mem_req_valid_o` / `mem_req_ready_i` / `mem_req_o` | out / in / out | one 64-bit beat to or from memory |
| `mem_rsp_valid_i` / `mem_rsp_ready_o` / `mem_rsp_i` | in / out / in | response to that beat |

**Handshake:** valid/ready on all four channels; no valid waits for its ready (R-C10). A memory
response comes at least one cycle after its request is taken.
**Backpressure:** a response stays valid and unchanged until `lsu_rsp_ready_i`.
**Latency:** a hit answers in the cycle after the request is taken. Load hits run one per cycle.
**Reset state:** every line invalid and clean, ready high.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `SIZE_BYTES` | 8192 | 8192, 16384 | cache size |

## Behaviour

`IDLE → LOOKUP`. A hit answers from `LOOKUP`; a load hit also takes the next request in the same
cycle. A store hit writes its bytes when its response is taken, and marks the line dirty.

A miss picks the empty way, else the LRU way. A dirty victim is written back first
(`WB_READ`/`WB_SEND`, 8 beats), then `REFILL` reads 8 beats. The requested word is kept from its
beat, and a store is merged into that beat before it is written, so the set is never read again.
`RESPOND` then answers.

The data array is 64 bits wide and addressed by `{set, word}`; tags, valid, dirty and LRU are per
set. Valid, dirty and LRU are flops because the SRAM is never reset. The SRAM read data is valid
for one cycle only, so a stalled hit and a write-back beat that memory has not taken yet are read
again.

## Exceptions and errors

If any refill beat answers with `err`, the line is not kept and the response carries `err` and
`errcode`. A write-back error is dropped, because no instruction waits for that line any more.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 1068 checks in 7 tests: load and store hit / miss / eviction, refill error | `verif/unit/tb_s1_dcache_basic.sv` |
| Architectural tests | not covered: it is not in the core | |
| Formal | not yet | |

## Known limitations

- One request at a time to memory; a line is 8 single-beat requests (no burst on I2).
- A store hit does not take the next request in its own cycle, because the single-port data SRAM
  cannot write and read together.
- No uncached path, no Zicbom/Zicboz/Zicbop yet.

## Open questions

- R-03 has two caches with nothing shared: this one and [`s1_icache`](s1_icache.md). They should
  end as one design, parameterised for I and D.
- **Attaching it.** The front side speaks I2 MEM-REQ, as `s1_cpu`'s `dmem` port does, so it is close.
  What is missing before it can sit on that port: the memory side moves a whole 512-bit line in one
  transfer (nothing on the other side does that), there is no uncached path for device regions, and
  `FENCE` / cache-block operations are not handled.
