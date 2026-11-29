// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_spi_regs -- bus-visible register file of the SPI master.
//
// Status:   [WIP -- spi]  (RTL unit-tested; repository CI passes)
// Contract: docs/modules/meds_s1_spi_regs.md
//
// A plain word-addressed write/read port is used for now. The AXI4-Lite
// wrapper (meds_s1_lite_regif) will connect to this port later without
// changing this module.
//
// Offset  Name    Access  Fields
// 0x00    CTRL    RW      [0] enable  [1] irq_en  [2] cpol  [3] cpha
// 0x04    DIV     RW      divider; 0 behaves as 1
// 0x0C    STATUS  RO      [0] busy    [1] rx_ready
// 0x14    TXDATA  WO      write starts a frame if enable=1; ignored while busy
// 0x18    RXDATA  RO      read clears rx_ready
//
module meds_s1_spi_regs #(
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

    // to / from the core
    output logic              enable_o,
    output logic              cpol_o,
    output logic              cpha_o,
    output logic [DIV_W-1:0]  div_o,
    output logic [WIDTH-1:0]  tx_data_o,
    output logic              start_o,
    input  logic [WIDTH-1:0]  rx_data_i,
    input  logic              busy_i,
    input  logic              done_i
);

  localparam logic [ADDR_W-1:0] ADDR_CTRL   = ADDR_W'('h00);
  localparam logic [ADDR_W-1:0] ADDR_DIV    = ADDR_W'('h04);
  localparam logic [ADDR_W-1:0] ADDR_STATUS = ADDR_W'('h0C);
  localparam logic [ADDR_W-1:0] ADDR_TXDATA = ADDR_W'('h14);
  localparam logic [ADDR_W-1:0] ADDR_RXDATA = ADDR_W'('h18);

  localparam int unsigned CTRL_ENABLE   = 0;
  localparam int unsigned CTRL_IRQ_EN   = 1;
  localparam int unsigned CTRL_CPOL     = 2;
  localparam int unsigned CTRL_CPHA     = 3;
  localparam int unsigned STATUS_BUSY   = 0;
  localparam int unsigned STATUS_RX_RDY = 1;

  // WIDTH must be at least 2 and WIDTH/DIV_W must fit in the bus word.
  if ((WIDTH < 2) || (WIDTH > BUS_W) || (DIV_W > BUS_W)) begin : g_param_check
    $error("meds_s1_spi_regs: require 2 <= WIDTH <= BUS_W and DIV_W <= BUS_W");
  end

  logic             irq_en_q;
  logic             rx_ready_q;
  logic [WIDTH-1:0] rx_data_q;
  logic             tx_wr_ok;

  // A write is dropped while a frame is running or about to start, so the
  // shift register can never be loaded with data that changed mid-frame.
  assign tx_wr_ok = we_i && (addr_i == ADDR_TXDATA) && !busy_i && !start_o;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      enable_o  <= 1'b0;
      irq_en_q  <= 1'b0;
      cpol_o    <= 1'b0;
      cpha_o    <= 1'b0;
      div_o     <= DIV_W'(DIV_DEFAULT);
      tx_data_o <= '0;
      start_o   <= 1'b0;
    end else begin
      // start_o is registered so tx_data_o is already updated when the
      // core sees it.
      start_o <= tx_wr_ok && enable_o;

      if (we_i && (addr_i == ADDR_CTRL)) begin
        enable_o <= wdata_i[CTRL_ENABLE];
        irq_en_q <= wdata_i[CTRL_IRQ_EN];
        cpol_o   <= wdata_i[CTRL_CPOL];
        cpha_o   <= wdata_i[CTRL_CPHA];
      end

      if (we_i && (addr_i == ADDR_DIV)) begin
        div_o <= wdata_i[DIV_W-1:0];
      end

      if (tx_wr_ok) begin
        tx_data_o <= wdata_i[WIDTH-1:0];
      end
    end
  end

  // Hold the most recently completed RX word until software reads RXDATA.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rx_data_q <= '0;
    end else if (done_i) begin
      rx_data_q <= rx_data_i;
    end
  end

  // Set wins over clear: a frame that completes in the same cycle as an
  // RXDATA read must not lose its ready flag.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)                              rx_ready_q <= 1'b0;
    else if (done_i)                          rx_ready_q <= 1'b1;
    else if (re_i && (addr_i == ADDR_RXDATA)) rx_ready_q <= 1'b0;
  end

  assign irq_o = irq_en_q & rx_ready_q;

  always_comb begin
    rdata_o = '0;

    unique case (addr_i)
      ADDR_CTRL: begin
        rdata_o[CTRL_ENABLE] = enable_o;
        rdata_o[CTRL_IRQ_EN] = irq_en_q;
        rdata_o[CTRL_CPOL]   = cpol_o;
        rdata_o[CTRL_CPHA]   = cpha_o;
      end

      ADDR_DIV: begin
        rdata_o[DIV_W-1:0] = div_o;
      end

      ADDR_STATUS: begin
        rdata_o[STATUS_BUSY]   = busy_i;
        rdata_o[STATUS_RX_RDY] = rx_ready_q;
      end

      ADDR_RXDATA: begin
        rdata_o[WIDTH-1:0] = rx_data_q;
      end

      default: begin
        rdata_o = '0;
      end
    endcase
  end

endmodule
