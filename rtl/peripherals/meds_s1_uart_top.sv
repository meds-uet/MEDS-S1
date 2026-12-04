// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_top.sv
// UART with AXI4-Lite register interface (MEDS-S1 WP9).
//
//   AXI4-Lite -> regs_axil -> tx_ctrl / tx_datapath -> tx_o
//                             rx_ctrl / rx_datapath <- rx_i
//                             baud_gen (shared by TX and RX)
//
// (module names above are shortened; the full names carry the meds_s1_uart_ prefix)
// rst_ni is active low, as everywhere else in MEDS-S1 (R-N6).

module meds_s1_uart_top #(
    parameter int CLK_HZ  = 100_000_000,   // default divisor is computed from these two
    parameter int BAUD    = 115_200,
    parameter int ADDR_W  = 8
) (
    input  logic                clk_i,
    input  logic                rst_ni,

    // AXI4-Lite slave
    input  logic [ADDR_W-1:0]   s_axi_awaddr_i,
    input  logic                s_axi_awvalid_i,
    output logic                s_axi_awready_o,
    input  logic [31:0]         s_axi_wdata_i,
    input  logic [3:0]          s_axi_wstrb_i,
    input  logic                s_axi_wvalid_i,
    output logic                s_axi_wready_o,
    output logic [1:0]          s_axi_bresp_o,
    output logic                s_axi_bvalid_o,
    input  logic                s_axi_bready_i,
    input  logic [ADDR_W-1:0]   s_axi_araddr_i,
    input  logic                s_axi_arvalid_i,
    output logic                s_axi_arready_o,
    output logic [31:0]         s_axi_rdata_o,
    output logic [1:0]          s_axi_rresp_o,
    output logic                s_axi_rvalid_o,
    input  logic                s_axi_rready_i,

    // serial pins
    input  logic                rx_i,
    output logic                tx_o
);

    localparam int FIFO_AW = 3;            // 8-entry FIFOs

    // ---------------- register block <-> core ----------------
    logic                parity_en;
    logic                ctrl_we;
    logic [15:0]         ctrl_ncox, divisor_rd;
    logic [7:0]          reg_wdata, rx_rdata;
    logic                push_tx, pop_rx;
    logic                tx_empty, tx_full, rx_empty, rx_full, tx_busy;
    logic [FIFO_AW:0]    tx_count, rx_count;
    logic                parity_err_p, frame_err_p, overrun_err_p;

    // ---------------- baud ----------------
    logic tick_16x, baud_tick;

    // ---------------- TX controller <-> datapath ----------------
    logic pop_tx, load_data_reg, tx_frame_load, tx_shift_en, tx_line_en;

    // ---------------- RX controller <-> datapath ----------------
    logic rx_sync, sample_en, bit_done, byte_done, parity_ok, stop_ok;
    logic rx_active, rx_shift_en, bit_cnt_en, bit_cnt_clr;
    logic rx_par_cap, rx_stop_cap, rx_data_ld, rx_fifo_wr;

    meds_s1_uart_regs_axil #(.ADDR_W(ADDR_W), .FIFO_AW(FIFO_AW)) u_regs (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .s_axi_awaddr_i   (s_axi_awaddr_i),
        .s_axi_awvalid_i  (s_axi_awvalid_i),
        .s_axi_awready_o  (s_axi_awready_o),
        .s_axi_wdata_i    (s_axi_wdata_i),
        .s_axi_wstrb_i    (s_axi_wstrb_i),
        .s_axi_wvalid_i   (s_axi_wvalid_i),
        .s_axi_wready_o   (s_axi_wready_o),
        .s_axi_bresp_o    (s_axi_bresp_o),
        .s_axi_bvalid_o   (s_axi_bvalid_o),
        .s_axi_bready_i   (s_axi_bready_i),
        .s_axi_araddr_i   (s_axi_araddr_i),
        .s_axi_arvalid_i  (s_axi_arvalid_i),
        .s_axi_arready_o  (s_axi_arready_o),
        .s_axi_rdata_o    (s_axi_rdata_o),
        .s_axi_rresp_o    (s_axi_rresp_o),
        .s_axi_rvalid_o   (s_axi_rvalid_o),
        .s_axi_rready_i   (s_axi_rready_i),
        .parity_en_o      (parity_en),
        .ctrl_we_o        (ctrl_we),
        .ctrl_ncox_o      (ctrl_ncox),
        .divisor_rd_i     (divisor_rd),
        .reg_wdata_o      (reg_wdata),
        .push_tx_o        (push_tx),
        .pop_rx_o         (pop_rx),
        .rx_rdata_i       (rx_rdata),
        .tx_empty_i       (tx_empty),
        .tx_full_i        (tx_full),
        .rx_empty_i       (rx_empty),
        .rx_full_i        (rx_full),
        .tx_busy_i        (tx_busy),
        .tx_count_i       (tx_count),
        .rx_count_i       (rx_count),
        .parity_err_p_i   (parity_err_p),
        .frame_err_p_i    (frame_err_p),
        .overrun_err_p_i  (overrun_err_p)
    );

    meds_s1_uart_baud_gen #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_baud (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .ctrl_we_i        (ctrl_we),
        .ctrl_ncox_i      (ctrl_ncox),
        .divisor_rd_o     (divisor_rd),
        .tick_16x_o       (tick_16x),
        .baud_tick_o      (baud_tick)
    );

    // ---------------- TX ----------------
    meds_s1_uart_tx_ctrl u_tx_ctrl (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .parity_en_i      (parity_en),
        .baud_tick_i      (baud_tick),
        .tx_fifo_empty_i  (tx_empty),
        .pop_tx_o         (pop_tx),
        .load_data_reg_o  (load_data_reg),
        .tx_frame_load_o  (tx_frame_load),
        .tx_shift_en_o    (tx_shift_en),
        .tx_line_en_o     (tx_line_en),
        .tx_busy_o        (tx_busy)
    );

    meds_s1_uart_tx_datapath #(.FIFO_AW(FIFO_AW)) u_tx_dp (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .parity_en_i      (parity_en),
        .reg_wdata_i      (reg_wdata),
        .push_tx_i        (push_tx),
        .pop_tx_i         (pop_tx),
        .load_data_reg_i  (load_data_reg),
        .tx_frame_load_i  (tx_frame_load),
        .tx_shift_en_i    (tx_shift_en),
        .tx_line_en_i     (tx_line_en),
        .tx_fifo_empty_o  (tx_empty),
        .tx_fifo_full_o   (tx_full),
        .tx_fifo_count_o  (tx_count),
        .tx_o             (tx_o)
    );

    // ---------------- RX ----------------
    meds_s1_uart_rx_ctrl u_rx_ctrl (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .parity_en_i      (parity_en),
        .rx_sync_i        (rx_sync),
        .sample_en_i      (sample_en),
        .bit_done_i       (bit_done),
        .byte_done_i      (byte_done),
        .parity_ok_i      (parity_ok),
        .stop_ok_i        (stop_ok),
        .rx_fifo_full_i   (rx_full),
        .rx_active_o      (rx_active),
        .rx_shift_en_o    (rx_shift_en),
        .bit_cnt_en_o     (bit_cnt_en),
        .bit_cnt_clr_o    (bit_cnt_clr),
        .rx_par_cap_o     (rx_par_cap),
        .rx_stop_cap_o    (rx_stop_cap),
        .rx_data_ld_o     (rx_data_ld),
        .rx_fifo_wr_o     (rx_fifo_wr),
        .parity_err_p_o   (parity_err_p),
        .frame_err_p_o    (frame_err_p),
        .overrun_err_p_o  (overrun_err_p)
    );

    meds_s1_uart_rx_datapath #(.FIFO_AW(FIFO_AW)) u_rx_dp (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .rx_i             (rx_i),
        .tick_16x_i       (tick_16x),
        .rx_active_i      (rx_active),
        .rx_shift_en_i    (rx_shift_en),
        .bit_cnt_en_i     (bit_cnt_en),
        .bit_cnt_clr_i    (bit_cnt_clr),
        .rx_par_cap_i     (rx_par_cap),
        .rx_stop_cap_i    (rx_stop_cap),
        .rx_data_ld_i     (rx_data_ld),
        .rx_fifo_wr_i     (rx_fifo_wr),
        .rx_sync_o        (rx_sync),
        .sample_en_o      (sample_en),
        .bit_done_o       (bit_done),
        .byte_done_o      (byte_done),
        .parity_ok_o      (parity_ok),
        .stop_ok_o        (stop_ok),
        .rx_fifo_full_o   (rx_full),
        .pop_rx_i         (pop_rx),
        .rx_rdata_o       (rx_rdata),
        .rx_fifo_empty_o  (rx_empty),
        .rx_fifo_count_o  (rx_count)
    );

endmodule
