# `meds_s1_spi_core`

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
| **Spec** | M-02 — SPI Master Peripheral, Driver and Flash Boot Path; SPI core behaviour, CPOL/CPHA modes 0–3 |
| **Source** | `rtl/peripherals/meds_s1_spi_core.sv` |
| **Testbench** | `verif/unit/tb_meds_s1_spi_core.sv` |

## Purpose

Implements the SPI master datapath and controller. It generates the serial clock and chip-select signals, transmits a WIDTH-bit word on MOSI, samples incoming MISO data, and reports transaction status.

The controller and shift registers are kept together because they share internal timing and state information.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `clk_i` | in | 1 | System clock | Single clock domain |
| `rst_ni` | in | 1 | Active-low reset | Asynchronous assertion |
| `enable_i` | in | 1 | Core enable | Must be high when a start request is accepted |
| `start_i` | in | 1 | Start request | Sampled in IDLE; use a pulse to request one frame |
| `cpol_i` | in | 1 | Clock polarity | Latched during LOAD |
| `cpha_i` | in | 1 | Clock phase | Latched during LOAD |
| `div_i` | in | DIV_W | Clock divider | Zero is treated as one |
| `tx_data_i` | in | WIDTH | Transmit word | Captured in LOAD |
| `rx_data_o` | out | WIDTH | Received word | Meaningful after a completed frame |
| `busy_o` | out | 1 | Core busy status | High in LOAD, TRANSFER, and DONE |
| `done_o` | out | 1 | Completion indication | High while FSM is in DONE |
| `sclk_o` | out | 1 | SPI serial clock | Idles at configured CPOL outside a transfer |
| `mosi_o` | out | 1 | Master output | Transmits most-significant bit first |
| `miso_i` | in | 1 | Master input | Sampled on configured SPI sampling edges |
| `cs_no` | out | 1 | Active-low chip select | Low while busy, including DONE |

**Handshake:** A start request is accepted when the FSM is in IDLE and both `enable_i` and `start_i` are high. There is no ready signal. The caller should issue a one-cycle start pulse.

**Latency:** A transaction passes through IDLE → LOAD → TRANSFER → DONE → IDLE. Transfer duration depends on WIDTH and the divider. `done_o` is asserted for the DONE state.

**Backpressure:** There is no mid-frame backpressure or pause interface.

**Reset state:** The FSM resets to IDLE. `busy_o` and `done_o` are low, chip select is inactive, and the shift registers and divider counter are cleared. SCLK is asynchronously reset low. On subsequent clock edges outside TRANSFER, it follows the live `cpol_i` input. CPOL and CPHA are latched during LOAD for the frame's edge interpretation.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---:|---|---|
| `WIDTH` | 8 | 2 or greater | Number of bits per frame |
| `DIV_W` | 16 | Positive width | Divider input and counter width |

The implementation requires `WIDTH >= 2`.

## Behaviour

The controller uses four states:

1. **IDLE:** Waits for `enable_i && start_i`.
2. **LOAD:** Captures `tx_data_i`, resets the bit counter, and latches CPOL/CPHA.
3. **TRANSFER:** Generates SCLK transitions, shifts transmit data, and samples MISO.
4. **DONE:** Indicates completion for one state cycle before returning to IDLE.

Data is transferred most-significant bit first.

SPI edge handling:

- CPHA=0: MISO is sampled on leading edges; MOSI advances on trailing edges.
- CPHA=1: MISO is sampled on trailing edges; MOSI advances on leading edges, except that the first bit is already presented during LOAD.

The divider produces one SCLK toggle every `max(div_i, 1)` system-clock cycles while transferring.

`SCLK frequency = f_clk / (2 * max(div_i, 1))`

CPOL and CPHA are latched during LOAD. Changes to those inputs during a frame do not alter its edge interpretation.

The final trailing edge ends the transfer, preserving the final SCLK pulse width.

## Exceptions and limitations

- A start request while disabled or outside IDLE is not accepted.
- A start request is not queued while the core is busy.
- Only one frame can be active at a time.
- No FIFO or multi-slave selection is provided.
- Word width is fixed by the `WIDTH` parameter.
- There is no error reporting for rejected start requests.
- The divider input is not latched for the entire frame; divider changes during a transfer can affect subsequent timing.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint and elaboration | PASS | `make lint` |
| Unit test | PASS — 73 checks | `verif/unit/tb_meds_s1_spi_core.sv` |
| SPI modes | PASS — modes 0–3 | Core testbench |
| Divider zero | PASS | Core testbench |
| Divider four | PASS | Core testbench |
| Full repository CI | PASS | `make ci` |

Formal verification and co-simulation have not been performed.

## Open work

No additional core RTL work is currently required for the implemented behaviour.

The divider input is intentionally read during the transfer rather than latched for the entire frame. If the project later requires divider changes to be ignored mid-frame, that behaviour will need a design change and dedicated verification.
