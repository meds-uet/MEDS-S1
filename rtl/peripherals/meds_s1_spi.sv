// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_spi -- SPI master peripheral (register file + SPI core).
//
// Status:   [WIP -- spi]  (RTL unit-tested; repository CI passes; AXI4-Lite integration pending)
// Contract: docs/modules/meds_s1_spi.md
//
// Pins: sclk_o, mosi_o, miso_i, cs_no (active low).
// The register port is plain write/read for now; meds_s1_lite_regif will
// drive it once the AXI4-Lite wrapper exists.
//
module meds_s1_spi #(
    parameter int unsigned WIDTH       = 8,
    parameter int unsigned DIV_W       = 16,
    parameter int unsigned BUS_W       = 32,
    parameter int unsigned ADDR_W      = 5,
    parameter int unsigned DIV_DEFAULT = 100
) (
    input  logic              clk_i,
    input  logic              rst_ni,

    // register port
    input  logic [ADDR_W-1:0] addr_i,
    input  logic [BUS_W-1:0]  wdata_i,
    input  logic              we_i,
    input  logic              re_i,
    output logic [BUS_W-1:0]  rdata_o,
    output logic              irq_o,

    // SPI pins
    output logic              sclk_o,
    output logic              mosi_o,
    input  logic              miso_i,
    output logic              cs_no
);

  logic             enable;
  logic             cpol;
  logic             cpha;
  logic [DIV_W-1:0] div;
  logic [WIDTH-1:0] tx_data;
  logic [WIDTH-1:0] rx_data;
  logic             start;
  logic             busy;
  logic             done;

  meds_s1_spi_regs #(
      .WIDTH       (WIDTH),
      .DIV_W       (DIV_W),
      .BUS_W       (BUS_W),
      .ADDR_W      (ADDR_W),
      .DIV_DEFAULT (DIV_DEFAULT)
  ) u_regs (
      .clk_i,
      .rst_ni,
      .addr_i,
      .wdata_i,
      .we_i,
      .re_i,
      .rdata_o,
      .irq_o,
      .enable_o  (enable),
      .cpol_o    (cpol),
      .cpha_o    (cpha),
      .div_o     (div),
      .tx_data_o (tx_data),
      .start_o   (start),
      .rx_data_i (rx_data),
      .busy_i    (busy),
      .done_i    (done)
  );

  meds_s1_spi_core #(
      .WIDTH (WIDTH),
      .DIV_W (DIV_W)
  ) u_core (
      .clk_i,
      .rst_ni,
      .enable_i  (enable),
      .start_i   (start),
      .cpol_i    (cpol),
      .cpha_i    (cpha),
      .div_i     (div),
      .tx_data_i (tx_data),
      .rx_data_o (rx_data),
      .busy_o    (busy),
      .done_o    (done),
      .sclk_o,
      .mosi_o,
      .miso_i,
      .cs_no
  );

endmodule
