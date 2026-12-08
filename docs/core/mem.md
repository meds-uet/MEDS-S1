# MEM: memory

**In one sentence:** MEM checks every load and store, reads memory for loads, and keeps stores in
a buffer until they commit.

![The memory stage](../figures/core-06-mem.svg)

Module: [`s1_mem`](../modules/s1_mem.md). Source: `rtl/core/s1_mem.sv`.

An instruction that does not touch memory passes straight through this stage in one clock. The
rest of this page is about the ones that do.

## The idea: a store must not reach memory early

Suppose a store is in MEM and the instruction ahead of it, in WB, traps. The store is younger than
the trap, so it must not happen. If MEM had already written memory, there would be no way to take
it back.

So MEM never writes memory directly. A store goes into the **store buffer**, marked
*uncommitted*. When the store reaches WB and commits, WB tells MEM (`sb_commit`), and only then
may the entry be written to memory. If a flush arrives instead, the uncommitted entries are
simply dropped.

## 1. Check the access

Before anything else, MEM asks: is this access allowed? The answer comes from outside the core.
MEM puts the address, size and direction on the `chk_*` ports, and the system answers in the same
clock:

| Answer | Meaning |
|---|---|
| `pma_fault_i` | nothing is mapped there, or not at this width |
| `pma_i` | the *attributes* of the region: may it be read twice safely? must accesses be aligned? does it support atomics? |
| `pmp_allow_i` | physical memory protection allows it (always 1 in this build: there is no PMP) |

An access that fails is not performed. The instruction carries a **load access fault** or a
**store access fault** to WB instead. Because the check is done *before* the store enters the
buffer, a bad store traps precisely.

**Alignment.** An ordinary load or store may be misaligned where the region allows it; the core
then performs it as two accesses. `LR`, `SC` and the AMOs must always be aligned, because a split
access would not be atomic. In this core an alignment violation is reported as an access fault.

## 2. Loads

A load first looks in the store buffer. An older store to the same address may still be waiting
there, and the load must see its data.

- Every byte the load needs is taken from the **youngest older store** that wrote it.
- Bytes that no buffered store covers are read from memory, over the `dmem` port.
- If the buffer covers all of them, **no memory read is made at all**.

![Store, then load](../figures/core-23-chart-storeload.svg)

The load then waits in the MEM/WB register until its data has arrived, is sign- or zero-extended,
and goes to WB. While it waits, `wb_pend_o` tells ID that this instruction's result is not
available yet.

!!! warning "Device registers are different"
    Reading some device registers has a side effect: reading a UART's receive register removes
    the byte. Such a region is marked *not idempotent* in its attributes. A load from it is never
    answered from the store buffer, and waits until it is the oldest instruction in the pipeline,
    so that it cannot be squashed after it has read.

## 3. Stores

A store that passes the checks takes a free entry at the tail of the store buffer. That is all MEM
does with it. The instruction carries on to WB.

The store buffer is a small queue, in program order:

```
   oldest                                    youngest
  [ committed | committed | uncommitted | uncommitted |  free  ]
    ^ drains to memory      ^ waiting for WB
```

- **Commit** (from WB): the oldest uncommitted entry becomes committed.
- **Drain**: the oldest committed entry is written to memory over `dmem`, then removed.
- **Flush**: every uncommitted entry is dropped. Committed entries stay: those stores happened.

The buffer needs no tags and no search to do this, because commits arrive in the same order the
entries were allocated. Three counters are enough.

## 4. Atomics

| Instruction | In MEM |
|---|---|
| `LR` | a load that also records a **reservation**: the address and size |
| `SC` | succeeds only if the reservation matches exactly. Then it is a store. Either way it clears the reservation |
| AMO (`AMOADD`, `AMOSWAP`, …) | reads the old value, computes the new one from it and `rs2`, and puts the new value in the store buffer |

An `SC` is checked like any other access *before* its reservation is looked at. An `SC` to an
unmapped address faults even if it holds no reservation. A flush clears the reservation.

## One memory port, three users

`dmem` carries one request at a time. When more than one thing wants it:

1. the second half of a load that is split across two beats goes first;
2. then a committed store waiting to drain;
3. then a new load.

Draining before new loads means a loop of loads cannot hold up a store that the program has
already executed.

## Fences, and stores that fail late

`FENCE` and `FENCE.I` wait in the MEM/WB register until the store buffer is empty, and only then
go to WB. So after a fence, every earlier store is in memory.

A store has already committed by the time it is written to memory. If the write then fails with a
bus error, it is too late for a precise trap: the error is reported on `store_err_o` for the
system to handle.

## What MEM hands to WB

The MEM/WB register holds a `mem_wb_t`: `rd`, `rd_we`, `result` (for a load, the data read), the
CSR write, the exception if any, `sb_alloc` (this instruction has a store-buffer entry to
commit), `next_pc`, `sys_op`, and the fields the RVFI trace needs.

There is **no `ready` from WB**. WB is combinational and always takes what MEM gives it.

## In the RTL

| Look for | It is |
|---|---|
| `accept` | the instruction enters MEM/WB this clock |
| `in_fault` | the access failed a check |
| `sb_head_q`, `sb_cnt_q`, `sb_ncom_q` | the store buffer: oldest entry, live entries, how many of those are committed |
| `mw_valid_q` | the MEM/WB register holds an instruction |
| `sc_skip` | an `SC` with no matching reservation: it fails without touching memory |
| parameter `STORE_BUF_N` | number of store-buffer entries |

```bash
make test-unit TB=tb_s1_mem
```

Reference page: [`s1_mem`](../modules/s1_mem.md).
