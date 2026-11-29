// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_spi_core -- SPI master datapath and controller.
//
// Status:   [WIP -- spi]  (RTL unit-tested; repository CI passes)
// Contract: docs/modules/meds_s1_spi_core.md
//
// One start_i pulse runs one WIDTH-bit frame:
//   IDLE -> LOAD -> TRANSFER -> DONE -> IDLE
//
// Datapath and controller share this module on purpose: the FSM and the
// shift registers read each other's internal signals directly, so nothing
// internal is exported as a port.
//
// Terms: "leading" edge = SCLK leaves its idle level (idle level = cpol),
// "trailing" edge = SCLK returns to it. Deriving both from cpol instead of
// separate rising/falling pulses keeps all four modes on one code path:
//   RX sample : leading edge if cpha=0, trailing edge if cpha=1
//   TX change : trailing edge if cpha=0; leading edge if cpha=1, except the
//               first one, because the MSB is already on MOSI from LOAD and
//               the slave has not sampled it yet
//
// SCLK frequency = f_clk / (2 * max(div_i, 1))
//
module meds_s1_spi_core #(
    parameter int unsigned WIDTH = 8,
    parameter int unsigned DIV_W = 16
) (
    input  logic             clk_i,
    input  logic             rst_ni,

    input  logic             enable_i,
    input  logic             start_i,
    input  logic             cpol_i,
    input  logic             cpha_i,
    input  logic [DIV_W-1:0] div_i,

    input  logic [WIDTH-1:0] tx_data_i,
    output logic [WIDTH-1:0] rx_data_o,

    output logic             busy_o,
    output logic             done_o,

    output logic             sclk_o,
    output logic             mosi_o,
    input  logic             miso_i,
    output logic             cs_no
);

  // The shift expressions below use [WIDTH-2:0], so WIDTH must be >= 2.
  if (WIDTH < 2) begin : g_param_check
    initial $error("meds_s1_spi_core: WIDTH must be >= 2");
  end

  localparam int unsigned CNT_W = $clog2(WIDTH + 1);

  typedef enum logic [1:0] {
    IDLE,
    LOAD,
    TRANSFER,
    DONE
  } state_e;

  state_e state_q, state_d;

  logic [DIV_W-1:0] div_cnt_q;
  logic [CNT_W-1:0] bit_cnt_q;
  logic [WIDTH-1:0] tx_shift_q;
  logic [WIDTH-1:0] rx_shift_q;
  logic             sclk_q;
  logic             cpol_q;
  logic             cpha_q;

  logic [DIV_W-1:0] div_eff;
  logic             in_xfer;
  logic             tick;
  logic             tick_lead;
  logic             tick_trail;
  logic             last_edge;
  logic             div_clr;
  logic             tx_shift_en;
  logic             rx_shift_en;

  // ---------------------------------------------------------------
  // Controller
  // ---------------------------------------------------------------

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) state_q <= IDLE;
    else         state_q <= state_d;
  end

  always_comb begin
    state_d = state_q;
    unique case (state_q)
      IDLE:     if (enable_i && start_i) state_d = LOAD;
      LOAD:     state_d = TRANSFER;
      TRANSFER: if (last_edge)           state_d = DONE;
      DONE:     state_d = IDLE;
      default:  state_d = IDLE;
    endcase
  end

  assign in_xfer = (state_q == TRANSFER);
  assign busy_o  = (state_q != IDLE);
  assign done_o  = (state_q == DONE);
  // CS stays low through DONE so it never rises on the same edge as the
  // final SCLK transition.
  assign cs_no   = ~busy_o;

  // ---------------------------------------------------------------
  // Baud tick: one per max(div_i, 1) clocks while in TRANSFER. The >=
  // (not ==) keeps the counter from running away if div_i is lowered
  // mid-frame.
  // ---------------------------------------------------------------

  assign div_eff = (div_i == '0) ? DIV_W'(1) : div_i;
  assign tick    = in_xfer && (div_cnt_q >= (div_eff - DIV_W'(1)));
  assign div_clr = !in_xfer || tick;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)      div_cnt_q <= '0;
    else if (div_clr) div_cnt_q <= '0;
    else              div_cnt_q <= div_cnt_q + DIV_W'(1);
  end

  // ---------------------------------------------------------------
  // SCLK and edge classification
  // ---------------------------------------------------------------

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)       sclk_q <= 1'b0;
    else if (!in_xfer) sclk_q <= cpol_i;
    else if (tick)     sclk_q <= ~sclk_q;
  end

  assign sclk_o     = sclk_q;
  assign tick_lead  = tick && (sclk_q == cpol_q);
  assign tick_trail = tick && (sclk_q != cpol_q);

  // The mode is latched at LOAD so a register write cannot change it
  // halfway through a frame.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      cpol_q <= 1'b0;
      cpha_q <= 1'b0;
    end else if (state_q == LOAD) begin
      cpol_q <= cpol_i;
      cpha_q <= cpha_i;
    end
  end

  // ---------------------------------------------------------------
  // Bit counter. It counts completed SCLK cycles (trailing edges) and
  // not samples, so the frame ends on the last trailing edge and the
  // final SCLK pulse keeps its full width in every mode.
  // ---------------------------------------------------------------

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)              bit_cnt_q <= '0;
    else if (state_q == LOAD) bit_cnt_q <= '0;
    else if (tick_trail)      bit_cnt_q <= bit_cnt_q + CNT_W'(1);
  end

  assign last_edge = tick_trail && (bit_cnt_q == CNT_W'(WIDTH - 1));

  // ---------------------------------------------------------------
  // TX / RX shift registers
  // ---------------------------------------------------------------

  assign tx_shift_en = cpha_q ? (tick_lead && (bit_cnt_q != '0)) : tick_trail;
  assign rx_shift_en = cpha_q ? tick_trail : tick_lead;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)              tx_shift_q <= '0;
    else if (state_q == LOAD) tx_shift_q <= tx_data_i;
    else if (tx_shift_en)     tx_shift_q <= {tx_shift_q[WIDTH-2:0], 1'b0};
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)              rx_shift_q <= '0;
    else if (rx_shift_en)     rx_shift_q <= {rx_shift_q[WIDTH-2:0], miso_i};
  end

  assign mosi_o    = tx_shift_q[WIDTH-1];
  assign rx_data_o = rx_shift_q;

endmodule
