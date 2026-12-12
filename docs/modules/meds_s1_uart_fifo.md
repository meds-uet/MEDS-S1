# `meds_s1_uart_fifo`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification, CODING_STANDARD R-C5 |
| **Source** | `rtl/peripherals/meds_s1_uart_fifo.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

The small synchronous FIFO used for both the transmit and the receive queue. It is a separate
module so the two sides share one tested piece of pointer logic.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i`, `rst_ni` | in | 1 | clock, reset | active-low reset, async assert, clears the pointers |
| `push_i` | in | 1 | write strobe | ignored while `full_o` is high |
| `data_in_i` | in | `WIDTH` | write data | sampled when the push is accepted |
| `pop_i` | in | 1 | read strobe | ignored while `empty_o` is high |
| `data_out_o` | out | `WIDTH` | oldest entry | valid only while `empty_o` is low |
| `empty_o`, `full_o` | out | 1 | state flags | combinational from the pointers |
| `count_o` | out | `AW + 1` | entries held | 0 to `2**AW` |

**Latency:** none. This is first-word-fall-through: the oldest entry is already on `data_out_o`, so a
consumer can read it and pop in the same clock.
**Backpressure:** a push into a full FIFO and a pop from an empty one are dropped silently.
**Reset state:** empty. The storage itself is not reset.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `WIDTH` | 8 | >= 1 | bits per entry |
| `AW` | 3 | >= 1 | address bits, depth is `2**AW` |

## Behaviour

Read and write pointers have one extra bit so a full FIFO can be told from an empty one. Storage is
a packed array of flops. That is deliberate: R-C5 only requires `meds_s1_sram` for FIFOs deeper than
32 entries, and the registered read of the SRAM wrapper would remove the fall-through behaviour the
controllers depend on. If the depth is ever raised past 32, the storage has to move into the wrapper.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | full, empty, overrun and drain cases through the UART | `verif/unit/tb_meds_s1_uart_top.sv`, tests T5 and T9 |
| Formal | none | |

## Known limitations

No almost-full or almost-empty flags, no flush, and no error flag for a dropped push or pop; the
UART turns a dropped receive into the overrun error itself.
