// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_fifo.sv
// Synchronous FIFO, 8 x 8 by default (AW = 3 -> depth 8).
// First-word-fall-through: data_out always shows the oldest entry, so a
// consumer can read data_out and pop in the same clock.
// data_out is only meaningful while !empty.
// Push when full and pop when empty are ignored.

module meds_s1_uart_fifo #(
    parameter int WIDTH = 8,
    parameter int AW    = 3
) (
    input  logic             clk_i,
    input  logic             rst_ni,

    input  logic             push_i,
    input  logic [WIDTH-1:0] data_in_i,

    input  logic             pop_i,
    output logic [WIDTH-1:0] data_out_o,

    output logic             empty_o,
    output logic             full_o,
    output logic [AW:0]      count_o
);

    // Storage is a packed array of flops, not an unpacked memory: at 8 entries
    // this FIFO is far below the 32-entry line above which R-C5 requires
    // meds_s1_sram, and a registered-read SRAM would also break the
    // first-word-fall-through behaviour the TX and RX controllers rely on.
    logic [(1<<AW)-1:0][WIDTH-1:0] mem;
    logic [AW:0]                   wptr, rptr;   // one extra bit tells full from empty

    assign empty_o    = (wptr == rptr);
    assign full_o     = (wptr[AW-1:0] == rptr[AW-1:0]) && (wptr[AW] != rptr[AW]);
    assign count_o    = wptr - rptr;
    assign data_out_o = mem[rptr[AW-1:0]];

    logic do_push, do_pop;

    assign do_push = push_i && !full_o;
    assign do_pop  = pop_i  && !empty_o;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            wptr <= '0;
            rptr <= '0;
        end else begin
            if (do_push) wptr <= wptr + 1'b1;
            if (do_pop)  rptr <= rptr + 1'b1;
        end
    end

    always_ff @(posedge clk_i) begin
        if (do_push) mem[wptr[AW-1:0]] <= data_in_i;
    end

endmodule
