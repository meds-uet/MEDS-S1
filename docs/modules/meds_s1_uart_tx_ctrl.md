# `meds_s1_uart_tx_ctrl`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification, state diagram in `docs/TX_CONTROLLER.drawio` |
| **Source** | `rtl/peripherals/meds_s1_uart_tx_ctrl.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

The transmit state machine. It watches the TX FIFO, fetches one byte at a time, lines the start bit
up with a bit boundary and then steps the shift register out one bit per `baud_tick`. It only
produces control strobes; the data path is `meds_s1_uart_tx_datapath`.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i`, `rst_ni` | in | 1 | clock, reset | active low, async assert, state goes to idle |
| `parity_en_i` | in | 1 | CTRL.PARITY_EN | read while a frame is running, so change it only when idle |
| `baud_tick_i` | in | 1 | bit tick | one clock wide |
| `tx_fifo_empty_i` | in | 1 | TX FIFO empty | |
| `pop_tx_o` | out | 1 | pop the TX FIFO | one clock |
| `load_data_reg_o` | out | 1 | latch the FIFO output into DATA_REG | same clock as `pop_tx_o` |
| `tx_frame_load_o` | out | 1 | load the framed byte into the shift register | only on a `baud_tick` |
| `tx_shift_en_o` | out | 1 | shift one bit | only on a `baud_tick` |
| `tx_line_en_o` | out | 1 | let the shift register drive `tx_o` | low while idle or waiting for the bit boundary |
| `tx_busy_o` | out | 1 | frame in progress | low only in the idle state |

**Reset state:** idle, `tx_busy_o` low, line disabled.

## Behaviour

States: `TX_IDLE`, `TX_FETCH`, `TX_SYNC`, `TX_SHIFT`, `TX_STOP`.

1. Idle until the FIFO is not empty, then `TX_FETCH`.
2. `TX_FETCH` pops the FIFO and latches the byte in one clock (the FIFO shows its oldest byte
   without a read strobe).
3. `TX_SYNC` waits for a `baud_tick` so the start bit gets a full bit time, then loads the frame.
4. `TX_SHIFT` shifts once per `baud_tick`. It leaves after 9 ticks without parity or 10 with parity.
5. `TX_STOP` holds the line for one more bit time, then returns to idle.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | frame waveform, length and gap checked | `verif/unit/tb_meds_s1_uart_top.sv`, tests T6 and T6b |
| Formal | none | |

## Known limitations

Because `TX_SYNC` waits for a `baud_tick` after the fetch, back-to-back frames start 11 bit times
apart without parity and 12 with it, one more than the frame itself. The receiver does not mind;
a faster transmitter would fetch the next byte during the stop bit.
