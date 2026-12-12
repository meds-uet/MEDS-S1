// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_rx_datapath.sv
// RX datapath: rx_i -> 2FF sync -> sample counter / rx_shift_reg -> parity+stop check
//              -> RX_DATA_REG -> RX_FIFO -> RDATA
//
// sample counter (4 bit) counts tick_16x while rx_active:
//   sample_en = pulse when count == 8   (middle of the bit)
//   bit_done  = pulse when count == 15  (end of the bit, counter wraps to 0)
//
// The diagram compares the counter value only. The counter changes once per
// tick_16x, so a bare "count == 8" would stay true for a whole tick period and
// the FSM would shift several times per bit. Both flags are therefore ANDed with
// cnt_en so they are exactly one clock wide.

module meds_s1_uart_rx_datapath #(
    parameter int FIFO_AW = 3
) (
    input  logic                clk_i,
    input  logic                rst_ni,

    input  logic                rx_i,
    input  logic                tick_16x_i,

    // from meds_s1_uart_rx_ctrl
    input  logic                rx_active_i,
    input  logic                rx_shift_en_i,
    input  logic                bit_cnt_en_i,
    input  logic                bit_cnt_clr_i,
    input  logic                rx_par_cap_i,
    input  logic                rx_stop_cap_i,
    input  logic                rx_data_ld_i,
    input  logic                rx_fifo_wr_i,

    // to meds_s1_uart_rx_ctrl
    output logic                rx_sync_o,
    output logic                sample_en_o,
    output logic                bit_done_o,
    output logic                byte_done_o,
    output logic                parity_ok_o,
    output logic                stop_ok_o,
    output logic                rx_fifo_full_o,

    // register block side (RDATA)
    input  logic                pop_rx_i,
    output logic [7:0]          rx_rdata_o,
    output logic                rx_fifo_empty_o,
    output logic [FIFO_AW:0]    rx_fifo_count_o
);

    // ---------------- SYNC 2FF CDC ----------------
    meds_s1_uart_sync u_sync (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .rx_i             (rx_i),
        .rx_sync_o        (rx_sync_o)
    );

    // ---------------- sample_cnt_reg (4 bit) ----------------
    logic [3:0] sample_cnt;
    logic       cnt_en;

    assign cnt_en = tick_16x_i & rx_active_i;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)            sample_cnt <= 4'd0;
        else if (!rx_active_i)  sample_cnt <= 4'd0;      // idle: always start from 0
        else if (cnt_en)        sample_cnt <= (sample_cnt == 4'd15) ? 4'd0
                                                                    : sample_cnt + 4'd1;
    end

    assign sample_en_o = cnt_en && (sample_cnt == 4'd8);
    assign bit_done_o  = cnt_en && (sample_cnt == 4'd15);

    // ---------------- rx_shift_reg (8 bit, LSB first) ----------------
    logic [7:0] rx_shift_reg;
    logic       sampled_bit;

    assign sampled_bit = rx_sync_o;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)              rx_shift_reg <= 8'h00;
        else if (rx_shift_en_i) rx_shift_reg <= {sampled_bit, rx_shift_reg[7:1]};
    end

    // ---------------- bit_cnt_reg (3 bit) ----------------
    logic [2:0] bit_cnt;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)              bit_cnt <= 3'd0;
        else if (bit_cnt_clr_i)   bit_cnt <= 3'd0;
        else if (bit_cnt_en_i)    bit_cnt <= bit_cnt + 3'd1;
    end

    assign byte_done_o = (bit_cnt == 3'd7);

    // ---------------- parity / stop capture and compare ----------------
    logic rx_parity_bit, rx_stop_bit;
    logic parity_bit;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            rx_parity_bit <= 1'b0;
            rx_stop_bit   <= 1'b0;
        end else begin
            if (rx_par_cap_i)  rx_parity_bit <= sampled_bit;
            if (rx_stop_cap_i) rx_stop_bit   <= sampled_bit;
        end
    end

    assign parity_bit = ^rx_shift_reg;                   // even parity of the received byte
    assign parity_ok_o  = (parity_bit == rx_parity_bit);
    assign stop_ok_o    = (rx_stop_bit == 1'b1);

    // ---------------- RX_DATA_REG and RX_FIFO ----------------
    logic [7:0] rx_data_reg;
    logic       rx_fifo_wr_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            rx_data_reg  <= 8'h00;
            rx_fifo_wr_q <= 1'b0;
        end else begin
            if (rx_data_ld_i) rx_data_reg <= rx_shift_reg;
            // rx_data_ld and rx_fifo_wr come in the same clock, so the FIFO
            // write is delayed by one clock to see the new RX_DATA_REG value.
            rx_fifo_wr_q <= rx_fifo_wr_i;
        end
    end

    meds_s1_uart_fifo #(.WIDTH(8), .AW(FIFO_AW)) u_rx_fifo (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .push_i           (rx_fifo_wr_q),
        .data_in_i        (rx_data_reg),
        .pop_i            (pop_rx_i),
        .data_out_o       (rx_rdata_o),
        .empty_o          (rx_fifo_empty_o),
        .full_o           (rx_fifo_full_o),
        .count_o          (rx_fifo_count_o)
    );

endmodule
