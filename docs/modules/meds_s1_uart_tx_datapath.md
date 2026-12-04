# `meds_s1_uart_tx_datapath`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification, block diagram in `docs/uart_datapaths.drawio` |
| **Source** | `rtl/peripherals/meds_s1_uart_tx_datapath.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

Holds the data side of the transmitter: the write register, the TX FIFO, the byte being sent, the
parity and framing logic, the shift register and the output flop for `tx_o`. The controller decides
when each step happens; this module does what it is told.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i`, `rst_ni` | in | 1 | clock, reset | active low, async assert |
| `parity_en_i` | in | 1 | parity on | selects the parity bit or a 1 in the frame |
| `reg_wdata_i` | in | 8 | bus write data | captured every clock |
| `push_tx_i` | in | 1 | FIFO push | must come one clock after the write that supplied `reg_wdata_i` |
| `pop_tx_i`, `load_data_reg_i`, `tx_frame_load_i`, `tx_shift_en_i`, `tx_line_en_i` | in | 1 | controller strobes | from `meds_s1_uart_tx_ctrl` |
| `tx_fifo_empty_o`, `tx_fifo_full_o` | out | 1 | FIFO flags | |
| `tx_fifo_count_o` | out | `FIFO_AW + 1` | FIFO fill level | |
| `tx_o` | out | 1 | serial output | registered, idles high |

**Reset state:** `tx_o` high, shift register all ones, FIFO empty.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `FIFO_AW` | 3 | >= 1 | TX FIFO depth is `2**FIFO_AW` |

## Behaviour

The frame is built as `{parity or 1, data[7:0], 0}`, with bit 0 being the start bit, and loaded into a
10-bit shift register. The register shifts right and fills with ones, so after the last real bit it
shows the stop bit and then the idle level on its own. Parity is even: the XOR of the eight data bits.
The output is registered so the pin cannot glitch when the controller changes state.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | bit-by-bit decode of `tx_o` with and without parity | `verif/unit/tb_meds_s1_uart_top.sv`, test T6 |
| Formal | none | |

## Known limitations

Even parity and one stop bit only. Odd parity would need another control bit in CTRL and an
inverter on the parity path in both datapaths.
