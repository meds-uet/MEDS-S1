// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_baud_gen.sv
// Baud rate generator, from the two "BAUD_RATE_GENERATOR" blocks in the datapath.
//
//   1) tick_16x : DIVISOR_REG / 16-bit BAUD_CNT_REG / CNT == DIVISOR / BAUD_TICK_REG
//   2) baud_tick: 4-bit BAUD_CNT_REG counting tick_16x / CNT == 15 / BAUD_TICK_REG
//
// tick_16x period = (DIVISOR + 1) clocks
// baud rate       = CLK_HZ / (16 * (DIVISOR + 1))
// Both ticks are exactly one clock wide.

module meds_s1_uart_baud_gen #(
    parameter int CLK_HZ = 100_000_000,
    parameter int BAUD   = 115_200
) (
    input  logic        clk_i,
    input  logic        rst_ni,

    input  logic        ctrl_we_i,         // CTRL register write
    input  logic [15:0] ctrl_ncox_i,       // new divisor, the CTRL.NCO field
    output logic [15:0] divisor_rd_o,      // read back for the CTRL register

    output logic        tick_16x_o,
    output logic        baud_tick_o
);

    // rounded divisor for the default baud rate
    localparam int DEFAULT_DIV = ((CLK_HZ + 8 * BAUD) / (16 * BAUD)) - 1;

    // ---------------- DIVISOR_REG ----------------
    logic [15:0] divisor_reg;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)        divisor_reg <= 16'(DEFAULT_DIV);
        else if (ctrl_we_i) divisor_reg <= ctrl_ncox_i;
    end
    assign divisor_rd_o = divisor_reg;

    // ---------------- 16x tick ----------------
    logic [15:0] cnt16;
    logic        match16;

    assign match16 = (cnt16 == divisor_reg);

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            cnt16      <= 16'd0;
            tick_16x_o <= 1'b0;
        end else if (ctrl_we_i) begin
            // a divisor change restarts the counter, otherwise a smaller
            // divisor would not be hit until the counter wraps
            cnt16      <= 16'd0;
            tick_16x_o <= 1'b0;
        end else begin
            tick_16x_o <= match16;
            cnt16      <= match16 ? 16'd0 : cnt16 + 16'd1;
        end
    end

    // ---------------- bit tick (divide tick_16x by 16) ----------------
    logic [3:0] cnt4;
    logic       match4;

    assign match4 = (cnt4 == 4'd15);

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            cnt4        <= 4'd0;
            baud_tick_o <= 1'b0;
        end else if (ctrl_we_i) begin
            cnt4        <= 4'd0;
            baud_tick_o <= 1'b0;
        end else begin
            baud_tick_o <= tick_16x_o && match4;       // 1 clk pulse
            if (tick_16x_o) cnt4 <= match4 ? 4'd0 : cnt4 + 4'd1;
        end
    end

endmodule
