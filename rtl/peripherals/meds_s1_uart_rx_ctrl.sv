// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_uart_rx_ctrl.sv
// RX controller FSM, built from RX_CONTROLLER.drawio
//
//   RX_IDLE --rx_sync==0--> RX_START --bit_done--> RX_DATA
//   RX_START --sample_en && rx_sync--> RX_IDLE           (start bit glitch)
//   RX_DATA  --sample_en && byte_done--> RX_DWAIT
//   RX_DWAIT --bit_done && parity_en--> RX_PARITY --bit_done--> RX_STOP
//   RX_DWAIT --bit_done && !parity_en-----------------------> RX_STOP
//   RX_STOP  --bit_done--> RX_IDLE        (frame accepted or dropped here)
//
// sample_en and bit_done must be ONE-clock pulses (see meds_s1_uart_rx_datapath).
// Moore : rx_active, bit_cnt_clr
// Mealy : everything else (needs sample_en / bit_done)

module meds_s1_uart_rx_ctrl (
    input  logic clk_i,
    input  logic rst_ni,

    input  logic parity_en_i,

    // from meds_s1_uart_rx_datapath
    input  logic rx_sync_i,          // synchronised rx line
    input  logic sample_en_i,        // pulse, middle of a bit (count == 8)
    input  logic bit_done_i,         // pulse, end of a bit    (count == 15)
    input  logic byte_done_i,        // bit_cnt == 7
    input  logic parity_ok_i,
    input  logic stop_ok_i,
    input  logic rx_fifo_full_i,

    // to meds_s1_uart_rx_datapath
    output logic rx_active_o,        // sample counter runs, cnt_en = tick_16x AND rx_active
    output logic rx_shift_en_o,
    output logic bit_cnt_en_o,
    output logic bit_cnt_clr_o,
    output logic rx_par_cap_o,
    output logic rx_stop_cap_o,
    output logic rx_data_ld_o,
    output logic rx_fifo_wr_o,

    // one-clock event pulses for the STATUS/ERR registers (not in the diagram)
    output logic parity_err_p_o,
    output logic frame_err_p_o,
    output logic overrun_err_p_o
);

    typedef enum logic [2:0] {
        RX_IDLE   = 3'd0,
        RX_START  = 3'd1,
        RX_DATA   = 3'd2,
        RX_DWAIT  = 3'd3,
        RX_PARITY = 3'd4,
        RX_STOP   = 3'd5
    } rx_state_t;

    rx_state_t rx_state, rx_next;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) rx_state <= RX_IDLE;
        else     rx_state <= rx_next;
    end

    logic frame_ok;
    assign frame_ok = stop_ok_i && (!parity_en_i || parity_ok_i);

    always_comb begin
        rx_next       = rx_state;

        rx_active_o     = 1'b1;
        rx_shift_en_o   = 1'b0;
        bit_cnt_en_o    = 1'b0;
        bit_cnt_clr_o   = 1'b0;
        rx_par_cap_o    = 1'b0;
        rx_stop_cap_o   = 1'b0;
        rx_data_ld_o    = 1'b0;
        rx_fifo_wr_o    = 1'b0;
        parity_err_p_o  = 1'b0;
        frame_err_p_o   = 1'b0;
        overrun_err_p_o = 1'b0;

        case (rx_state)
            RX_IDLE: begin
                rx_active_o   = 1'b0;
                bit_cnt_clr_o = 1'b1;
                if (rx_sync_i == 1'b0) rx_next = RX_START;
            end

            RX_START: begin
                if (sample_en_i && rx_sync_i) rx_next = RX_IDLE;   // glitch
                else if (bit_done_i)        rx_next = RX_DATA;
            end

            RX_DATA: begin
                if (sample_en_i) begin
                    rx_shift_en_o = 1'b1;
                    bit_cnt_en_o  = 1'b1;
                    if (byte_done_i) rx_next = RX_DWAIT;
                end
            end

            RX_DWAIT: begin
                if (bit_done_i) begin
                    if (parity_en_i) rx_next = RX_PARITY;
                    else           rx_next = RX_STOP;
                end
            end

            RX_PARITY: begin
                if (sample_en_i) rx_par_cap_o = 1'b1;
                if (bit_done_i)  rx_next    = RX_STOP;
            end

            RX_STOP: begin
                if (sample_en_i) rx_stop_cap_o = 1'b1;
                if (bit_done_i) begin
                    // rx_stop_bit / rx_parity_bit were captured at the mid-bit
                    // pulses, so stop_ok / parity_ok are valid here.
                    if (frame_ok && !rx_fifo_full_i) begin
                        rx_data_ld_o = 1'b1;
                        rx_fifo_wr_o = 1'b1;
                    end
                    if (!stop_ok_i)                    frame_err_p_o   = 1'b1;
                    if (parity_en_i && !parity_ok_i)     parity_err_p_o  = 1'b1;
                    if (frame_ok && rx_fifo_full_i)    overrun_err_p_o = 1'b1;
                    rx_next = RX_IDLE;
                end
            end

            default: rx_next = RX_IDLE;
        endcase
    end

endmodule
