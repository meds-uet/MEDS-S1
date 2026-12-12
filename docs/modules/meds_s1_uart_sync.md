# `meds_s1_uart_sync`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification |
| **Source** | `rtl/peripherals/meds_s1_uart_sync.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

Brings the asynchronous serial input `rx_i` into the system clock domain with a two-flop
synchroniser, so the receiver state machine never sees a signal that can change right at a clock edge.
It is its own module so that every clock domain crossing in the design is easy to find.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i` | in | 1 | clock | destination domain |
| `rst_ni` | in | 1 | reset | active low, async assert |
| `rx_i` | in | 1 | raw serial line | may change at any time, no timing relation to `clk_i` |
| `rx_sync_o` | out | 1 | synchronised line | two clocks behind `rx_i`, safe to use in the `clk_i` domain |

**Latency:** two clocks.
**Reset state:** both flops reset to 1, because the idle level of a UART line is high. This means no
false start bit is seen when reset is released.

## Parameters

None.

## Behaviour

Two flops in series, no logic between them. The first flop may go metastable; the second gives it a
full clock period to settle.

## Exceptions and errors

None. A glitch shorter than one clock may be missed or may pass through as a one-clock pulse; the
receiver rejects start-bit glitches by sampling again in the middle of the start bit.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | covered by the receiver tests, including glitch rejection | `verif/unit/tb_meds_s1_uart_top.sv`, test T7 |
| Formal | none | |

## Known limitations

No mean-time-between-failures estimate has been made for the target technology, so the
two-flop depth is a convention here, not a calculated choice.
