# `s1_icache_datapath`

| | |
|---|---|
| **Status** | WIP — unit-verified; not attached to the core |
| **Owner** | @MuhammadUsman0001 |
| **Backup** | _(assign)_ |
| **Project** | R-03 (caches, Zicbom and the SRAM wrapper) |
| **Spec** | SPEC §15, §17; INTERFACES.md §8 |
| **Source** | `rtl/cache/s1_icache_datapath.sv` |
| **Testbench** | `verif/unit/tb_s1_icache_datapath.sv` |

## Purpose

The storage half of the instruction cache: tag arrays, data arrays and replacement state, and the
comparison that turns them into `hit`. It has no state machine of its own; it is driven by
[`s1_icache_controller`](s1_icache_controller.md) and instantiated only by
[`s1_icache`](s1_icache.md).

**Every array is a `meds_s1_sram`** (R-C5): one tag array and one data array per way, and one
replacement array for the set.

## Interface contract

| Signal | Dir | Meaning | Contract |
|---|---|---|---|
| `req_addr_i` | in | fetch address | selects the set to read |
| `refill_sel_i`, `refill_addr_i` | in | refill address | takes priority over `req_addr_i` |
| `refill_we_i`, `refill_way_sel_i`, `refill_data_i` | in | write a whole line into one way | |
| `refill_valid_i` | in | the valid bit to write | `0` writes an invalid entry: this is the only way to invalidate a line |
| `hit_o`, `hit_way_o` | out | hit, and which way (one-hot) | valid one cycle after the address: the SRAM read is registered |
| `lru_way_o` | out | the way to replace next | |
| `rsp_data_o` | out | the 32-bit word at the address | valid with `hit_o` |

**Reset:** the arrays are not reset, so every entry is undefined. An invalidation sweep (writes with
`refill_valid_i = 0` over every set) is needed before a lookup can be trusted. Nothing does that
sweep today.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `CACHE_SIZE_KB` | 16 | 8, 16 | capacity |
| `LINE_SIZE_BYTES` | 64 | 64 | line size |
| `ASSOCIATIVITY` | 2 | 2 | ways. Other values fail at elaboration: only 2-way LRU is implemented |
| `ADDR_WIDTH` | 40 | | physical address bits |

## Behaviour

- The address is split into tag, set index and line offset. Both ways of the set are read together;
  the way whose stored tag matches and is valid is the hit.
- The line is 512 bits wide per way, and the 32-bit word is picked out of it by the offset. (Review
  suggested 64-bit-wide ways addressed by `{index, word}`, which is one block RAM per way instead of
  eight.)
- Replacement is one bit per set: on a hit or a refill it is set to the *other* way. It is stored in
  an SRAM padded to a byte, and forwarded when it is being written, because the SRAM returns the old
  value on a read during a write.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 28 checks: refill and read-back of both ways, hit detection, word selection, replacement, invalidation | `verif/unit/tb_s1_icache_datapath.sv` |

## Known limitations

See [`s1_icache`](s1_icache.md). Specific to this module: no reset of the arrays, and the wide data
array.
