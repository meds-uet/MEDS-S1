# `meds_s1_uart_rx_datapath`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top` |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification, block diagram in `docs/uart_datapaths.drawio` |
| **Source** | `rtl/peripherals/meds_s1_uart_rx_datapath.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

The data side of the receiver: input synchroniser, bit-time counter, shift register, bit counter,
parity and stop checks, the holding register and the RX FIFO. It produces the timing pulses the
controller steps on and stores the received bytes until the CPU reads them.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i`, `rst_ni` | in | 1 | clock, reset | active low, async assert |
| `rx_i` | in | 1 | raw serial line | asynchronous, synchronised inside |
| `tick_16x_i` | in | 1 | 16x tick | one clock wide |
| `rx_active_i`, `rx_shift_en_i`, `bit_cnt_en_i`, `bit_cnt_clr_i`, `rx_par_cap_i`, `rx_stop_cap_i`, `rx_data_ld_i`, `rx_fifo_wr_i` | in | 1 | controller strobes | from `meds_s1_uart_rx_ctrl` |
| `rx_sync_o` | out | 1 | synchronised line | for the start-bit check |
| `sample_en_o`, `bit_done_o` | out | 1 | mid-bit and end-of-bit pulses | exactly one clock wide |
| `byte_done_o`, `parity_ok_o`, `stop_ok_o` | out | 1 | frame status | |
| `rx_fifo_full_o`, `rx_fifo_empty_o` | out | 1 | FIFO flags | |
| `pop_rx_i` | in | 1 | pop the RX FIFO | from the register block |
| `rx_rdata_o` | out | 8 | oldest received byte | valid while `rx_fifo_empty_o` is low |
| `rx_fifo_count_o` | out | `FIFO_AW + 1` | FIFO fill level | |

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `FIFO_AW` | 3 | >= 1 | RX FIFO depth is `2**FIFO_AW` |

## Behaviour

A 4-bit counter counts `tick_16x` while `rx_active_i` is high and is held at zero otherwise, so a
glitch that sends the controller back to idle leaves no stale count. `sample_en_o` fires at count 8
and `bit_done_o` at count 15. Both are gated with the tick, which makes them one clock wide; without
that, a count of 8 would stay true for a whole tick period and the controller would shift
several times per bit. Data is shifted in least significant bit first. Parity is checked against the even
parity of the received byte.

The received byte is latched in a holding register at the end of the stop bit and written to the FIFO one
clock later, so the FIFO sees the new value and not the previous one.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | `make lint` |
| Unit test | receive paths, bit-time tolerance and overrun through the UART | `verif/unit/tb_meds_s1_uart_top.sv`, tests T7 to T9 |
| Formal | none | |

## Known limitations

Tolerates about 2 percent bit-time error (tested at 1.6 percent). Even parity only.
