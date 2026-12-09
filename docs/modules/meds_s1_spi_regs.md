# `meds_s1_spi_regs`

| | |
|---|---|
| **Status** | Implemented — unit tested |
| **Owner** | @https://github.com/Nooorrr66 |
| **Backup** | @https://github.com/Nooorrr66 |
| **Project** | M-02 — SPI Master Peripheral, Driver and Flash Boot Path |
| **Track** | Fabric & Periph |
| **Tier** | Mentee |
| **Team size** | 2 |
| **Duration** | 6 weeks |
| **Priority** | P1 |
| **Work packages** | WP9, WP14 |
| **Spec** | M-02 — SPI Master Peripheral, Driver and Flash Boot Path; register-map and I4 AXI4-Lite integration targets |
| **Source** | `rtl/peripherals/meds_s1_spi_regs.sv` |
| **Testbench** | `verif/unit/tb_meds_s1_spi_regs.sv` |

## Purpose

Implements the software-visible register file for the SPI master. It stores control and divider configuration, accepts transmit data, exposes received data and status, and generates an interrupt when enabled and received data is ready.

The current bus interface is a simple word-addressed read/write port. An AXI4-Lite adapter is intended to be connected later.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i` | in | 1 | System clock | Single clock domain |
| `rst_ni` | in | 1 | Active-low reset | Asynchronous assertion |
| `addr_i` | in | ADDR_W | Register address | Supplies register offset |
| `wdata_i` | in | BUS_W | Write data | Supplies data for writes |
| `we_i` | in | 1 | Write enable | Writes addressed writable register |
| `re_i` | in | 1 | Read enable | RXDATA reads clear receive-ready |
| `rdata_o` | out | BUS_W | Read data | Combinationally reflects selected register |
| `irq_o` | out | 1 | Interrupt request | High when IRQ enable and RX-ready are both high |
| `enable_o` | out | 1 | SPI enable | Drives core enable |
| `cpol_o` | out | 1 | Clock polarity | Drives core configuration |
| `cpha_o` | out | 1 | Clock phase | Drives core configuration |
| `div_o` | out | DIV_W | Divider value | Drives core divider input |
| `tx_data_o` | out | WIDTH | Transmit data | Holds most recently accepted TX word |
| `start_o` | out | 1 | Start pulse | Registered request to start a frame |
| `rx_data_i` | in | WIDTH | Core receive data | Captured when `done_i` is asserted |
| `busy_i` | in | 1 | Core busy status | Prevents TX writes during a frame |
| `done_i` | in | 1 | Core completion | Captures RX data and sets RX-ready |

**Address decoding:** The complete `addr_i` value is compared directly against the register offsets. The interface does not shift addresses or perform alignment decoding.

**Handshake:** This module does not implement a bus protocol handshake. The caller supplies address, write data, write enable, and read enable.

**Latency:** Writes to control, divider, and TX data registers are clocked. `start_o` is registered, so TX data is updated before the core sees the start request. Read data is combinational.

**Backpressure:** There is no bus backpressure signal. A TXDATA write is ignored while `busy_i` is high or while a previous start pulse is pending.

**Reset state:** Enable, interrupt enable, CPOL, CPHA, TX data, start, RX data, and RX-ready are cleared. The divider is initialized to `DIV_DEFAULT`.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---:|---|---|
| `WIDTH` | 8 | 2 to BUS_W | Width of SPI words |
| `DIV_W` | 16 | Positive, no greater than BUS_W | Divider register width |
| `BUS_W` | 32 | At least WIDTH and DIV_W | Register data width |
| `ADDR_W` | 5 | Must represent all register offsets | Register address width |
| `DIV_DEFAULT` | 100 | Must fit in DIV_W bits | Reset divider value |

The implementation checks that `2 <= WIDTH <= BUS_W` and `DIV_W <= BUS_W`.

## Register map

| Offset | Register | Access | Description |
|---:|---|---|---|
| `0x00` | CTRL | RW | Control and SPI mode |
| `0x04` | DIV | RW | Clock divider |
| `0x0C` | STATUS | RO | Busy and receive-ready status |
| `0x14` | TXDATA | WO | Transmit data; accepted write requests a frame |
| `0x18` | RXDATA | RO | Most recently received word |

### CTRL — 0x00

| Bit | Field | Description |
|---:|---|---|
| 0 | ENABLE | Enables SPI transactions |
| 1 | IRQ_EN | Enables receive-ready interrupt |
| 2 | CPOL | SPI clock polarity |
| 3 | CPHA | SPI clock phase |

### DIV — 0x04

Bits `[DIV_W-1:0]` hold the divider value. A value of zero is interpreted by the SPI core as one.

### STATUS — 0x0C

| Bit | Field | Description |
|---:|---|---|
| 0 | BUSY | Reflects `busy_i` |
| 1 | RX_RDY | Indicates that a completed receive word is available |

### TXDATA — 0x14

A write is accepted only when the core is not busy and no start request is pending. The written word is stored in `tx_data_o`.

If `enable_o` is high, a registered `start_o` pulse requests a transfer on the core.

Writes while busy or while a start is pending are dropped. There is no queue.

A TXDATA write while disabled updates the stored TX word but does not generate a start pulse.

### RXDATA — 0x18

Returns the most recently captured receive word. Reading this address with `re_i` asserted clears the receive-ready flag.

When `done_i` and an RXDATA read occur in the same cycle, completion takes priority and RX-ready remains set.

### Interrupt

`irq_o = irq_en_q & rx_ready_q`

The interrupt is asserted when interrupt enable and receive-ready are both high.

## Exceptions and errors

- Unmapped read addresses return zero.
- Writes to unsupported addresses have no effect.
- Writes to read-only registers have no effect.
- TXDATA writes are dropped while busy or while a start request is pending.
- There is no bus error response for invalid accesses.
- There is no queue or explicit acknowledgement for dropped writes.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint and elaboration | PASS | `make lint` |
| Unit test | PASS — 34 checks | `verif/unit/tb_meds_s1_spi_regs.sv` |
| Reset and register behaviour | PASS | Register testbench |
| TX acceptance and busy protection | PASS | Register testbench |
| RX capture and read-to-clear | PASS | Register testbench |
| Interrupt behaviour | PASS | Register testbench |
| Full repository CI | PASS | `make ci` |

Formal verification and co-simulation have not been performed.

## Known limitations

- The current interface is a simple register port, not AXI4-Lite.
- No byte write strobes are supported.
- No bus error response is provided.
- There is no TX FIFO or buffering for writes made while busy.
- Read data is combinational and depends on the current address.

## Open work

- Confirm the final register-map contract during SoC bus integration.
- Integrate the shared AXI4-Lite register adapter according to I4.
- Define and verify how unsupported addresses and writes to read-only registers should be handled at the integrated bus interface.
