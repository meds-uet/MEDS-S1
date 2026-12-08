# Putting the core in a system

This page is for someone who wants to instantiate the core: in a testbench, on an FPGA, or as the
start of the SoC. It describes the ports of `s1_cpu` and what has to be connected to each.

![s1_cpu](../figures/core-02-cpu.svg)

`s1_cpu` (`rtl/core/s1_cpu.sv`) is the module to instantiate. Do not instantiate `s1_core`
directly: it is the pipeline without its CSRs.

## The ports

| Port group | Direction | What to connect |
|---|---|---|
| `clk_i`, `rst_ni` | in | one clock. Reset is active low: assert it asynchronously, release it synchronously |
| `imem_*` | out / in | instruction memory, [I2 MEM-REQ](#the-memory-protocol-i2-mem-req) |
| `dmem_*` | out / in | data memory and devices, I2 MEM-REQ |
| `chk_*` out, `pma_i`, `pma_fault_i` in | | the [memory-map query](#the-memory-map-query): "what is at this address?" |
| `irq_m_ext_i`, `irq_m_timer_i`, `irq_m_soft_i` | in | the three machine interrupts. Level-sensitive. Tie low if unused |
| `fence_i_o` | out | pulses when `FENCE.I` commits. Connect to an instruction cache's flush; otherwise leave open |
| `store_err_o`, `store_err_addr_o` | out | a store failed on the bus after it had committed |
| `rvfi_o` | out | the RVFI trace: one record per instruction that commits or traps |

| Parameter | Default | Meaning |
|---|---|---|
| `RESET_PC` | `0x1000` | address of the first instruction after reset |
| `HART_ID` | 0 | the value of the `mhartid` CSR |
| `U_MODE_PRESENT` | 0 | leave at 0: user mode is not verified |

After reset the core is in machine mode with interrupts disabled, and starts fetching at
`RESET_PC`. It presents no request while reset is asserted.

## The memory protocol: I2 MEM-REQ

Both memory ports use the same small request/response protocol. The core is always the one that
asks.

```
                 request                                response
 core  ── req_valid, req (mem_req_t) ──►  memory  ── rsp_valid, rsp (mem_rsp_t) ──►  core
       ◄── req_ready ──                           ◄── rsp_ready ──
```

A request is accepted on a clock where `req_valid` and `req_ready` are both high. The response
comes on a later clock where `rsp_valid` and `rsp_ready` are both high.

**`mem_req_t`**

| Field | Meaning |
|---|---|
| `addr` | byte address |
| `we` | 1 = write, 0 = read |
| `be` | byte enables, one per byte of the 8-byte beat |
| `wdata` | write data |
| `size` | log2 of the number of bytes: 0, 1, 2 or 3 |
| `mode` | privilege mode of the access |
| `id` | a tag, returned with the response |

**`mem_rsp_t`**

| Field | Meaning |
|---|---|
| `id` | the tag of the request this answers |
| `rdata` | read data |
| `err` | the access failed. On a fetch it becomes an instruction access fault; on a load, a load access fault |

Rules the core follows, and that whatever you connect may rely on:

- **`req_valid` never waits for `req_ready`.** Once the core raises `req_valid` it keeps the
  request unchanged until it is accepted.
- **One request at a time** on each port. The core does not send a second request before the
  first has been answered.
- **Byte lanes are fixed**, as in AXI: the byte at address *A* is always on lane *A* mod 8, for
  reads and for writes. A one-byte read of address 5 arrives in `rdata[47:40]`.
- **`imem` only reads**, always a whole 8-byte beat.
- An access that crosses an 8-byte boundary is sent as two requests, low address first.

Rules for what you connect:

- Answer every accepted request exactly once.
- `req_ready` may depend on `req_valid`. A memory that is always ready can tie it high.
- A response may come in the clock after the request or many clocks later. The core waits.

The simplest thing that works is a RAM that accepts a request every clock and answers on the next
one. That is what the test harness uses (`verif/ACT4/tb/tb_meds_s1_act.sv`), and it is a good
model to copy.

## The memory-map query

The core has to know some things about an address *before* it accesses it: whether anything is
there, and what kind of thing it is. The core does not contain the memory map, so it asks.

For every data access in MEM, the core drives:

| Output | Meaning |
|---|---|
| `chk_addr_o`, `chk_size_o` | the address and size |
| `chk_rd_o`, `chk_wr_o` | it is a read; it is a write (an AMO is both) |
| `chk_priv_o` | the privilege mode |

and you answer **combinationally, in the same clock**:

| Input | Meaning |
|---|---|
| `pma_fault_i` | nothing is mapped at this address, or not at this size |
| `pma_i.idempotent` | reading twice gives the same result and has no side effect. True for memory, false for most device registers |
| `pma_i.strong_order` | accesses must reach the device in program order |
| `pma_i.align_natural` | a misaligned access here is an error |
| `pma_i.atomic_lrsc`, `pma_i.atomic_amo` | the region supports `LR`/`SC`; the region supports AMOs |
| `pma_i.cacheable` | a cache may keep a copy. Unused until there is a cache |

!!! warning "Answer `pma_fault_i = 1` for every unmapped address"
    This is what makes a store to a bad address trap **before** it enters the store buffer. If
    you answer "fine" and the bus later says "error", the store has already committed and the
    error can only be reported on `store_err_o`, imprecisely.

In the full platform this decoder will be generated from the SoC description. Today you write it:
a few address comparisons. The harness has one for three regions.

## Interrupts and the CLINT

The timer and software interrupts normally come from a **CLINT**. The repository has one,
[`meds_s1_clint`](../modules/meds_s1_clint.md):

| Offset | Register | |
|---|---|---|
| `0x0000` | `msip` | bit 0 drives `msip_o` → `irq_m_soft_i` |
| `0x4000` | `mtimecmp` | `mtip_o` is high while `mtime` ≥ `mtimecmp` → `irq_m_timer_i` |
| `0xBFF8` | `mtime` | counts while `rtc_tick_i` is high |

The CLINT is an AXI4-Lite peripheral and the core's data port is MEM-REQ, so something has to
translate. [`meds_s1_mem_lite_bridge`](../modules/meds_s1_mem_lite_bridge.md) does exactly that:
one MEM-REQ access in, one AXI4-Lite read or write out.

`irq_m_ext_i` is meant for an interrupt controller. The PLIC in the repository
([`meds_s1_plic`](../modules/meds_s1_plic.md)) is a skeleton: its ports are fixed, its logic is not
written yet.

## A complete small system

The ACT4 harness is the smallest complete system around `s1_cpu`, and it is the best worked
example in the repository:

![The ACT4 harness](../figures/core-10-act4-harness.svg)

| Address | Size | What |
|---|---|---|
| `0x0200_0000` | 64 KiB | CLINT, through the bridge |
| `0x0300_0000` | 4 KiB | a test device that raises interrupts |
| `0x8000_0000` | 8 MiB | RAM, for both `imem` and `dmem` |
| everything else | | `pma_fault_i` = 1 |

## Things to know before you build on it

- **No caches.** `imem` and `dmem` go straight to whatever you connect. The cache modules in
  `rtl/cache/` are merged but not connected to the core.
- **No multiply or divide.** Compile software with `-march=rv64iac_zicsr_zifencei`, not
  `rv64imac`. A multiply instruction traps as illegal.
- **Loads from device registers can repeat.** If an interrupt is taken while a load from a
  non-idempotent region is in WB, that load is executed again after the handler returns. The
  device sees two reads. Avoid enabling interrupts around reads that have side effects, until
  this is closed.
- **Timing has not been measured.** The core has not been synthesised.

The [status page](../status.md) has the full list.
