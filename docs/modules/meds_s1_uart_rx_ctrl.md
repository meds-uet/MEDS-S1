# `meds_s1_uart_rx_ctrl`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification, state diagram in `docs/RX_CONTROLLER.drawio` |
| **Source** | `rtl/peripherals/meds_s1_uart_rx_ctrl.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

The receive state machine. It waits for a start bit, steps through the data, optional parity and
stop bit using the mid-bit and end-of-bit pulses from the data path, and decides at the end of
the frame whether to keep the byte and which error pulses to raise.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i`, `rst_ni` | in | 1 | clock, reset | active low, async assert, state goes to idle |
| `parity_en_i` | in | 1 | CTRL.PARITY_EN | |
| `rx_sync_i` | in | 1 | synchronised serial line | low means start bit |
| `sample_en_i`, `bit_done_i` | in | 1 | mid-bit and end-of-bit pulses | must be exactly one clock wide |
| `byte_done_i` | in | 1 | bit counter is at 7 | the bit being sampled now is the eighth data bit |
| `parity_ok_i`, `stop_ok_i` | in | 1 | check results | valid at the end of the stop bit |
| `rx_fifo_full_i` | in | 1 | RX FIFO full | |
| `rx_active_o` | out | 1 | sample counter runs | low only in idle |
| `rx_shift_en_o`, `bit_cnt_en_o`, `bit_cnt_clr_o`, `rx_par_cap_o`, `rx_stop_cap_o` | out | 1 | data path strobes | |
| `rx_data_ld_o`, `rx_fifo_wr_o` | out | 1 | keep the byte | raised together, only for a good frame with room in the FIFO |
| `parity_err_p_o`, `frame_err_p_o`, `overrun_err_p_o` | out | 1 | error events | one clock each, at the end of the stop bit |

## Behaviour

States: `RX_IDLE`, `RX_START`, `RX_DATA`, `RX_DWAIT`, `RX_PARITY`, `RX_STOP`.

A low line moves idle to `RX_START`. If the line is high again at the middle of the start bit it was a
glitch and the machine returns to idle. Data bits are shifted in at each mid-bit pulse. At the end of
the stop bit the frame is accepted when the stop bit was 1 and, with parity on, the parity matched.
A frame with a bad stop bit raises `frame_err_p_o`, one with bad parity raises `parity_err_p_o`, and in
both cases the byte is dropped. A good frame that finds the FIFO full raises `overrun_err_p_o` and is
dropped; the bytes already in the FIFO are kept.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | good frames, parity error, frame error, glitch, overrun, bit-time tolerance | `verif/unit/tb_meds_s1_uart_top.sv`, tests T7 to T9 |
| Formal | none | |

## Known limitations

The line is sampled once per bit, in the middle, with no majority vote, so noise on that single
sample is not filtered. There is no break detection: a line held low shows up as a frame error
followed by another start bit.
