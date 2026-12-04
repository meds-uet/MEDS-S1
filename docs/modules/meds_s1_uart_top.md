# `meds_s1_uart_top`

| | |
|---|---|
| **Status** | WIP — works in simulation, register map is a placeholder until the WP9 spec is final |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification, overview in `docs/modules/UART.md` |
| **Source** | `rtl/peripherals/meds_s1_uart_top.sv` |
| **Testbench** | `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

The complete UART: an AXI4-Lite slave in front of a transmitter, a receiver and a shared baud
generator. It exists as its own module so an SoC integrates one block with one bus port and two
serial pins, and does not have to know about the eight modules inside.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i` | in | 1 | clock | single domain, bus and serial logic share it |
| `rst_ni` | in | 1 | reset | active low, async assert, sync de-assert done by the caller |
| `s_axi_*_i`, `s_axi_*_o` | | | AXI4-Lite slave | one outstanding read and one outstanding write, every response is OKAY |
| `rx_i` | in | 1 | serial input | asynchronous, synchronised inside (2 flops) |
| `tx_o` | out | 1 | serial output | registered, idles high |

**Handshake:** standard AXI valid/ready. A write is accepted only when both `AWVALID` and `WVALID`
are up and the previous write response has been taken.
**Reset state:** `tx_o` high, both FIFOs empty, parity off, divisor set from `CLK_HZ` and `BAUD`.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `CLK_HZ` | 100000000 | > 0 | input clock frequency, used for the reset value of the divisor |
| `BAUD` | 115200 | > 0, so that the divisor fits in 16 bits | baud rate the divisor resets to |
| `ADDR_W` | 8 | >= 5 | AXI address width; only bits [4:2] are decoded |

The FIFO depth is fixed at 8 (local parameter `FIFO_AW = 3`).

## Behaviour

Registers and bus handling are in `meds_s1_uart_regs_axil`, framing in the two datapath/controller
pairs, timing in `meds_s1_uart_baud_gen`. The top only wires them together; it has no logic of
its own. Frame format is 8 data bits, optional even parity, one stop bit, least significant bit first.

## Exceptions and errors

Parity error, frame error and receiver overrun are latched as sticky flags in the ERR register and
cleared by writing 1 to them. There are no interrupt outputs yet.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | 191 checks | `verif/unit/tb_meds_s1_uart_top.sv` |
| Co-simulation | not applicable | |
| Formal | none | |

## Known limitations

No interrupt line, no hardware flow control, no break detection, fixed 8-entry FIFOs, even parity
only, one stop bit. Change `CTRL` only while the link is idle.

## Open questions

Whether the final peripheral bus for MEDS-S1 is AXI4-Lite or the `meds_s1_lite` contract used by
the other peripherals. The register map offsets other than RDATA and WDATA are placeholders.
