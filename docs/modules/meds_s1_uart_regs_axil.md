# `meds_s1_uart_regs_axil`

| | |
|---|---|
| **Status** | WIP — verified only through `meds_s1_uart_top`, register map is a placeholder |
| **Owner** | `akaMudassarHussain` |
| **Project** | WP9 (UART peripheral integration) |
| **Spec** | WP9 UART register specification |
| **Source** | `rtl/peripherals/meds_s1_uart_regs_axil.sv` |
| **Testbench** | none of its own, exercised by `verif/unit/tb_meds_s1_uart_top.sv` |

## Purpose

The AXI4-Lite slave and the register file of the UART. It turns bus reads and writes into the
small set of strobes and values the rest of the UART uses (push a byte, pop a byte, set parity,
set the divisor) and collects status and error flags for the CPU to read.

## Register map

| Offset | Name | Access | Bits |
|---|---|---|---|
| `0x00` | CTRL | RW | [0] PARITY_EN (even), [31:16] NCO divisor |
| `0x04` | STATUS | RO | [0] TX_EMPTY, [1] TX_FULL, [2] RX_EMPTY, [3] RX_FULL, [4] TX_BUSY |
| `0x08` | ERR | W1C | [0] PARITY_ERR, [1] FRAME_ERR, [2] OVERRUN_ERR |
| `0x0C` | FIFO_LVL | RO | [3:0] TX level, [11:8] RX level |
| `0x10` | RDATA | RO | [7:0] oldest received byte, reading it pops the RX FIFO |
| `0x14` | WDATA | WO | [7:0] byte to send |
| `0x18`, `0x1C` | reserved | | read as 0, writes ignored |

## Interface contract

| Signal | Dir | Meaning | Contract |
|---|---|---|---|
| `clk_i`, `rst_ni` | in | clock, reset | active-low reset, async assert |
| `s_axi_*` | | AXI4-Lite slave | one write and one read in flight, BRESP and RRESP always OKAY |
| `parity_en_o` | out | CTRL.PARITY_EN | register output |
| `ctrl_we_o`, `ctrl_ncox_o` | out | divisor write strobe and new value | strobe is high for one clock when byte 2 or byte 3 of CTRL is written |
| `reg_wdata_o`, `push_tx_o` | out | byte for the TX FIFO and its push strobe | the push comes one clock after the bus write, see below |
| `pop_rx_o`, `rx_rdata_i` | out / in | RX FIFO read side | pop is combinational with the read address phase |
| `*_p_i` | in | one-clock error pulses from the receiver | latched into ERR |

**Latency:** write response one clock after both channels are valid; read data registered, one clock
after the address is accepted.
**Backpressure:** `AWREADY` and `WREADY` rise together, only when `AWVALID`, `WVALID` are both up and
no write response is pending. `ARREADY` rises when no read response is pending.
**Reset state:** parity off, ERR cleared, `RVALID` and `BVALID` low.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `ADDR_W` | 8 | >= 5 | address width, bits [4:2] pick the register |
| `FIFO_AW` | 3 | >= 1 | FIFO pointer width, sets the width of the level fields |

## Behaviour

Byte strobes are honoured: PARITY_EN needs `WSTRB[0]`, each half of the divisor needs its own strobe,
and a byte not strobed keeps its old value. A WDATA write needs `WSTRB[0]` and is dropped when the
TX FIFO is full. The byte goes into a register every clock and is pushed one clock later, so the
FIFO sees the value that was on the bus during the write. ERR bits are sticky; a new event wins over
a simultaneous clear. Reading RDATA with an empty FIFO returns 0 and pops nothing.

## Exceptions and errors

There is no bus error response. Reads and writes to unmapped or read-only offsets are accepted and
ignored.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean, four unused-bit warnings waived with a reason | `verif/verilator.vlt` |
| Unit test | covered by the top-level testbench | `verif/unit/tb_meds_s1_uart_top.sv` |
| Formal | none | |

## Known limitations

Only address bits [4:2] are decoded, so the map repeats every 32 bytes. A frame that is already
running uses the new CTRL setting from the moment it is written, so change CTRL only while the link is idle.

## Open questions

Offsets other than RDATA and WDATA are placeholders until the WP9 register spec is fixed.
