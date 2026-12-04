// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_sync.sv
// 2-flop synchroniser for rx_i (SYNC FF1 -> SYNC FF2).
// Resets to 1 because the idle level of the line is high.

module meds_s1_uart_sync (
    input  logic clk_i,
    input  logic rst_ni,
    input  logic rx_i,
    output logic rx_sync_o
);
    logic ff1;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            ff1     <= 1'b1;
            rx_sync_o <= 1'b1;
        end else begin
            ff1     <= rx_i;
            rx_sync_o <= ff1;
        end
    end
endmodule
