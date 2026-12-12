# `meds_s1_uart_baud_gen`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification |
| **Source** | `rtl/peripherals/meds_s1_uart_baud_gen.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

Produces the two timing pulses the UART needs from the system clock: `tick_16x`, sixteen times per
bit, which the receiver uses to find the middle of each bit, and `baud_tick`, once per bit, which the
transmitter uses to step through a frame. It also holds the divisor register so that the CPU can
read it back and change it.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i`, `rst_ni` | in | 1 | clock, reset | active-low reset, async assert |
| `ctrl_we_i` | in | 1 | divisor write strobe | one clock, from the register block |
| `ctrl_ncox_i` | in | 16 | new divisor | sampled when `ctrl_we_i` is high |
| `divisor_rd_o` | out | 16 | current divisor | read-back for CTRL |
| `tick_16x_o` | out | 1 | 16x tick | exactly one clock wide |
| `baud_tick_o` | out | 1 | bit tick | exactly one clock wide, every 16th `tick_16x_o` |

**Reset state:** divisor at its default, both counters and both ticks cleared.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `CLK_HZ` | 100000000 | > 0 | clock frequency |
| `BAUD` | 115200 | > 0, `CLK_HZ / (16 * BAUD)` must be at least 1 | baud rate the divisor resets to |

## Behaviour

`tick_16x` repeats every `DIVISOR + 1` clocks, so the baud rate is `CLK_HZ / (16 * (DIVISOR + 1))`.
The reset value is `round(CLK_HZ / (16 * BAUD)) - 1`, which is 53 for 100 MHz and 115200 baud.
Writing the divisor clears both counters and both ticks, so a smaller new divisor takes effect at
once and not after the old counter wraps (up to about 65 000 clocks).

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | tick periods and a divisor change are checked | `verif/unit/tb_meds_s1_uart_top.sv`, test T6c |
| Formal | none | |

## Known limitations

The divisor is 16 bits, so the slowest baud rate is `CLK_HZ / (16 * 65536)`. The baud rate error from
rounding the divisor is not reported anywhere. At 100 MHz and 115200 baud the divisor 53 gives
115741 baud, about 0.5 percent fast, well inside the 2 percent the receiver tolerates.
