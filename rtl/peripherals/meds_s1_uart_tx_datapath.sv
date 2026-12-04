// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_tx_datapath.sv
// TX datapath: WDATA_REG -> TX_FIFO -> DATA_REG -> parity + framing -> TX_SHIFT_REG -> tx_o
//
// framed_data[9:0] = { parity (or 1), data[7:0], start(0) }
//                      Q9             Q8..Q1      Q0
// TX_SHIFT_REG shifts right and fills with 1, so after the last real bit the
// register outputs 1s (that is the stop bit and the idle level).

module meds_s1_uart_tx_datapath #(
    parameter int FIFO_AW = 3
) (
    input  logic                clk_i,
    input  logic                rst_ni,

    input  logic                parity_en_i,

    // from the register block
    input  logic [7:0]          reg_wdata_i,
    input  logic                push_tx_i,

    // from meds_s1_uart_tx_ctrl
    input  logic                pop_tx_i,
    input  logic                load_data_reg_i,
    input  logic                tx_frame_load_i,
    input  logic                tx_shift_en_i,
    input  logic                tx_line_en_i,

    // to meds_s1_uart_tx_ctrl / registers
    output logic                tx_fifo_empty_o,
    output logic                tx_fifo_full_o,
    output logic [FIFO_AW:0]    tx_fifo_count_o,

    output logic                tx_o
);

    // ---------------- WDATA_REG ----------------
    // captures the bus data every clock; push_tx comes one clock after the
    // write, so the FIFO sees the value that was on the bus during the write.
    logic [7:0] wdata_reg;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) wdata_reg <= 8'h00;
        else     wdata_reg <= reg_wdata_i;
    end

    // ---------------- TX_FIFO ----------------
    logic [7:0] fifo_data_out;

    meds_s1_uart_fifo #(.WIDTH(8), .AW(FIFO_AW)) u_tx_fifo (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .push_i           (push_tx_i),
        .data_in_i        (wdata_reg),
        .pop_i            (pop_tx_i),
        .data_out_o       (fifo_data_out),
        .empty_o          (tx_fifo_empty_o),
        .full_o           (tx_fifo_full_o),
        .count_o          (tx_fifo_count_o)
    );

    // ---------------- DATA_REG ----------------
    logic [7:0] data_reg;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)                data_reg <= 8'h00;
        else if (load_data_reg_i) data_reg <= fifo_data_out;
    end

    // ---------------- parity + framing (combinational) ----------------
    logic       parity_bit;
    logic [9:0] framed_data;

    assign parity_bit  = ^data_reg;                           // even parity
    assign framed_data = { (parity_en_i ? parity_bit : 1'b1),   // Q9
                           data_reg,                          // Q8..Q1
                           1'b0 };                            // Q0 = start bit

    // ---------------- TX_SHIFT_REG ----------------
    logic [9:0] tx_shift_reg;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)                 tx_shift_reg <= 10'h3FF;
        else if (tx_frame_load_i)  tx_shift_reg <= framed_data;
        else if (tx_shift_en_i)    tx_shift_reg <= {1'b1, tx_shift_reg[9:1]};
    end

    // ---------------- tx_o pin ----------------
    // registered so the pin never sees a glitch from the controller outputs
    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) tx_o <= 1'b1;
        else     tx_o <= tx_line_en_i ? tx_shift_reg[0] : 1'b1;
    end

endmodule
