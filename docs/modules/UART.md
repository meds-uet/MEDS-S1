# UART with AXI4-Lite (MEDS-S1 WP9)

SystemVerilog RTL built from `docs/uart_datapaths.drawio`, `docs/TX_CONTROLLER.drawio`
and `docs/RX_CONTROLLER.drawio`.

Every module has its own page in this folder (`meds_s1_uart_<name>.md`). This page is the
overview. All modules take `clk_i` and an active-low, asynchronous-assert `rst_ni`.

## Files

| File | What it is | Diagram block |
|---|---|---|
| `rtl/peripherals/meds_s1_uart_top.sv` | top level, wires everything together | whole page |
| `rtl/peripherals/meds_s1_uart_regs_axil.sv` | AXI4-Lite slave and registers | WDATA (0x14), RDATA (0x10), CTRL, `CTRL_WE`, `CTRL_NCOX` |
| `rtl/peripherals/meds_s1_uart_baud_gen.sv` | `tick_16x` and `baud_tick` | both BAUD_RATE_GENERATOR blocks, DIVISOR_REG |
| `rtl/peripherals/meds_s1_uart_tx_ctrl.sv` | TX state machine | TX_CONTROLLER |
| `rtl/peripherals/meds_s1_uart_tx_datapath.sv` | WDATA_REG, TX_FIFO, DATA_REG, parity + framing, TX_SHIFT_REG, `tx_o` | TX half of the datapath |
| `rtl/peripherals/meds_s1_uart_rx_ctrl.sv` | RX state machine | RX_CONTROLLER |
| `rtl/peripherals/meds_s1_uart_rx_datapath.sv` | sync, sample counter, shift reg, bit counter, parity/stop check, RX_DATA_REG, RX_FIFO | RX half of the datapath |
| `rtl/peripherals/meds_s1_uart_sync.sv` | 2-flop synchroniser for `rx_i` | SYNC 2FF CDC |
| `rtl/peripherals/meds_s1_uart_fifo.sv` | 8 x 8 FIFO, read data visible without a read strobe | TX_FIFO, RX_FIFO |

Baud rate = `clk / (16 * (NCO + 1))`. The reset value of the divisor is worked out from
the `CLK_HZ` and `BAUD` parameters (100 MHz, 115200 gives 53).

## Register map

RDATA and WDATA offsets come from your datapath. The rest is a placeholder map, change it
to match the WP9 register spec.

| Offset | Name | Access | Bits |
|---|---|---|---|
| 0x00 | CTRL | RW | [0] PARITY_EN (even), [31:16] NCO divisor |
| 0x04 | STATUS | RO | [0] TX_EMPTY, [1] TX_FULL, [2] RX_EMPTY, [3] RX_FULL, [4] TX_BUSY |
| 0x08 | ERR | W1C | [0] PARITY_ERR, [1] FRAME_ERR, [2] OVERRUN_ERR |
| 0x0C | FIFO_LVL | RO | [3:0] TX level, [11:8] RX level |
| 0x10 | RDATA | RO | [7:0], reading it pops the RX FIFO |
| 0x14 | WDATA | WO | [7:0], a write while TX_FULL is dropped |
| 0x18, 0x1C | reserved | | read 0 |

Change CTRL only while the link is idle. Writing the NCO field restarts the baud counters.

## Run it

    make test-unit TB=meds_s1_uart_top     # build with Verilator and run the testbench
    make lint                              # whole RTL tree, warnings are errors
    make check                             # conventions and documentation gates

The testbench has 191 checks. It also writes every state change of the two controllers to
`fsm_arcs.log` in the directory it runs from; a script that compares that log with the arrows in
the two controller diagrams is not in this repository yet.

## Where the RTL differs from the drawings

These are the places where a literal copy of the diagram would not work. The RTL does
the right thing, so the drawings should be updated to match.

1. **`sample_en` and `bit_done` are one-clock pulses.** The sample counter only moves on
   `tick_16x`, so `count == 8` stays true for a whole tick period. The FSM would shift
   several times per bit. The RTL uses `cnt_en && (count == 8)` and `cnt_en && (count == 15)`.
2. **The gate for `cnt_en` is an AND**, `tick_16x & rx_active`. In the datapath it is drawn
   with the OR-gate shape.
3. **The sample counter also clears while `rx_active` is 0.** Without this, a glitch that
   sends the FSM back to RX_IDLE at count 8 leaves the counter at 8 and the next frame is
   sampled at the wrong place.
4. **RX_FIFO write is delayed one clock.** The controller raises `rx_data_ld` and
   `rx_fifo_wr` together, so the FIFO would store the old RX_DATA_REG value.
   The datapath shows RX_DATA_REG loading on `sample_en`; the RTL loads it on `rx_data_ld`
   (end of the stop bit), as in the RX controller diagram.
5. **TX_SHIFT bubble:** remove `tx_shift_en = 1'b1` from inside the state. It only
   happens on a `baud_tick`, which is already written on the arrows.
6. **Error flags.** The RX controller gives one-clock pulses (`parity_err_p`, `frame_err_p`,
   `overrun_err_p`) on the RX_STOP to RX_IDLE arrow. The register block keeps them as
   sticky bits.
7. **`tx_o` is registered**, so the pin cannot glitch when the controller changes state.
8. **Divisor change** clears the 16-bit counter, otherwise a smaller divisor is not hit
   until the old counter wraps around (about 65 000 clocks).

## Things to know

- Back-to-back frames start 11 bit times apart without parity and 12 with it, one more than
  the frame itself (10 and 11). TX_SYNC waits for a
  `baud_tick` after the FIFO read, so the line stays high for one extra bit between frames.
  The receiver does not mind. To get full speed, fetch the next byte while the stop
  bit is going out.
- Change `PARITY_EN` and the divisor only when the link is idle. A frame that is already
  running uses whatever the setting is at each step.
- The receiver finishes at the end of the stop bit and takes the byte there. It tolerates
  about 2 percent bit-time error (tested at 1.6 percent).
- Parity is even. Odd parity would need one more control bit and an XOR in both datapaths.
