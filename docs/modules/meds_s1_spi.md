# `meds_s1_spi`

| | |
|---|---|
| **Status** | WIP — RTL implemented; SoC bus integration pending |
| **Owner** | @https://github.com/Nooorrr66 |
| **Backup** | @https://github.com/Nooorrr66 |
| **Project** | M-02 — SPI Master Peripheral, Driver and Flash Boot Path |
| **Track** | Fabric & Periph |
| **Tier** | Mentee |
| **Team size** | 2 |
| **Duration** | 6 weeks |
| **Priority** | P1 |
| **Work packages** | WP9, WP14 |
| **Spec** | `Spec` §24, FR-15; `specs/INTERFACES.md` §3 — I4 AXI4-Lite integration target; pending |
| **Source** | `rtl/peripherals/meds_s1_spi.sv` |
| **Testbench** | `verif/unit/tb_meds_s1_spi.sv` |

## Purpose

Implements an SPI master peripheral for the MEDS-S1 SoC. It combines a software-visible register file with an SPI master core.

The peripheral supports all four SPI modes (CPOL/CPHA), configurable clock division, WIDTH-bit transmit and receive words, and a receive-ready interrupt.

The current implementation exposes a simple register read/write interface. Integration with the MEDS-S1 AXI4-Lite peripheral subtree through `meds_s1_lite_regif` remains pending.

## Architecture

The top-level module instantiates two submodules:

| Instance | Module | Responsibility |
|---|---|---|
| `u_regs` | `meds_s1_spi_regs` | Stores configuration, handles register accesses, captures received data, generates IRQ |
| `u_core` | `meds_s1_spi_core` | Controls SPI timing, transmission, reception, and chip select |

The register file supplies the core with enable, CPOL, CPHA, divider, transmit data, and start signals. The core returns received data, busy status, and completion status.

## Interface contract

### Clock and reset

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `clk_i` | Input | 1 | System clock |
| `rst_ni` | Input | 1 | Active-low asynchronous reset |

### Current register interface

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `addr_i` | Input | `ADDR_W` | Register address |
| `wdata_i` | Input | `BUS_W` | Write data |
| `we_i` | Input | 1 | Write enable |
| `re_i` | Input | 1 | Read enable |
| `rdata_o` | Output | `BUS_W` | Combinational read data |
| `irq_o` | Output | 1 | Receive-ready interrupt |

This is a simple register interface. It does not implement AXI4-Lite request/response channels. Addresses are compared directly against the listed byte offsets; no address shifting or alignment decoding is performed.

### SPI pins

| Signal | Direction | Width | Meaning |
|---|---|---:|---|
| `sclk_o` | Output | 1 | SPI serial clock |
| `mosi_o` | Output | 1 | Master-out, slave-in |
| `miso_i` | Input | 1 | Master-in, slave-out |
| `cs_no` | Output | 1 | Active-low chip select |

## Parameters

| Parameter | Default | Meaning |
|---|---:|---|
| `WIDTH` | 8 | SPI transfer width in bits |
| `DIV_W` | 16 | Clock-divider width |
| `BUS_W` | 32 | Register data width |
| `ADDR_W` | 5 | Register address width |
| `DIV_DEFAULT` | 100 | Reset divider value |

The register file requires `2 <= WIDTH <= BUS_W`, `DIV_W <= BUS_W`, and `DIV_DEFAULT` to fit in `DIV_W` bits. The core requires `WIDTH >= 2`.

## Register map

| Offset | Register | Access | Description |
|---|---|---|---|
| `0x00` | CTRL | RW | Enable, interrupt enable, CPOL, CPHA |
| `0x04` | DIV | RW | SPI clock divider |
| `0x0C` | STATUS | RO | Busy and receive-ready status |
| `0x14` | TXDATA | WO | Transmit data; accepted write requests a transfer |
| `0x18` | RXDATA | RO | Most recently received data; read clears RX-ready |

### CTRL — 0x00

| Bit | Name | Description |
|---:|---|---|
| 0 | ENABLE | Enables SPI transactions |
| 1 | IRQ_EN | Enables receive-ready interrupt |
| 2 | CPOL | SPI clock polarity |
| 3 | CPHA | SPI clock phase |

### STATUS — 0x0C

| Bit | Name | Description |
|---:|---|---|
| 0 | BUSY | Core busy status |
| 1 | RX_RDY | A received word is available |

## Behaviour

1. Software configures CTRL and DIV.
2. Software writes a word to TXDATA.
3. A TXDATA write is accepted only when the core is not busy and no start pulse is pending.
4. If the peripheral is enabled, the register file generates a registered start pulse.
5. The core transmits the word most-significant bit first and samples MISO according to CPOL and CPHA.
6. On completion, the register file captures the received word and sets RX-ready.
7. If IRQ_EN is set, `irq_o` is asserted while RX-ready is set.
8. Reading RXDATA with `re_i` asserted clears RX-ready. A simultaneous completion takes priority over the clear.

The core supports all four SPI modes. A divider value of zero is interpreted as one.

The clock frequency is:

`SCLK frequency = f_clk / (2 * max(divider, 1))`

## Exceptions and limitations

- TXDATA writes while busy or while a start request is pending are dropped.
- A TXDATA write while disabled updates the stored transmit word but does not start a transfer.
- There is no TX FIFO or RX FIFO.
- A new completed transfer can overwrite unread receive data.
- There is no bus error response for unsupported addresses.
- The current register interface has no AXI4-Lite handshake or byte strobes.
- The peripheral supports one active transfer at a time.
- AXI4-Lite integration through `meds_s1_lite_regif` is not yet implemented.

## Verification status

| Layer | Status | Where |
|---|---|---|
| SPI core | PASS — 73 checks | `verif/unit/tb_meds_s1_spi_core.sv` |
| Register file | PASS — 34 checks | `verif/unit/tb_meds_s1_spi_regs.sv` |
| Top-level integration | PASS — 21 checks | `verif/unit/tb_meds_s1_spi.sv` |
| SPI modes | PASS — modes 0–3 | Core testbench |
| Divider handling | PASS — zero and four tested | Core testbench |
| Repository structure/documentation checks | PASS | `make check` |
| Lint and elaboration | PASS | `make lint` |
| Full unit suite | PASS — 4,334 checks | `make test-unit` |
| Repository CI | PASS | `make ci` |
| AXI4-Lite/I4 conformance | Pending | Future integration |

The passing simulation and CI results verify the current RTL and repository checks. They do not establish AXI4-Lite or complete SoC integration.

## Remaining M-02 project work

The current SPI RTL and its unit tests are implemented. The following catalogue deliverables remain outside the current implementation:

1. Integrate the peripheral with `meds_s1_lite_regif` according to the I4 AXI4-Lite interface contract.
2. Add the peripheral to `soc.yaml` and implement the required chip-select bank.
3. Verify the peripheral against a behavioural SPI flash model, including reading a known pattern.
4. Agree the HAL driver API with M-04, including `spi_init`, `spi_xfer`, and `spi_read_flash`.
5. Implement the HAL driver and a flash-read example application.
6. Coordinate with M-04 on the second-stage boot-loader requirements and driver interface.
7. Complete the catalogue's literature-review note covering JEDEC SFDP, a QSPI flash datasheet, and SD-card SPI-mode initialization.

These are project-level deliverables; they are not claimed as completed by the current RTL implementation.
