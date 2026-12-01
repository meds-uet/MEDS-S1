// uart_tx_ctrl.sv
// TX controller FSM, built from TX_CONTROLLER.drawio
//
//   TX_IDLE --!tx_fifo_empty--> TX_FETCH --> TX_SYNC --baud_tick--> TX_SHIFT
//   TX_SHIFT --baud_tick && tx_cnt==tx_last--> TX_STOP --baud_tick--> TX_IDLE
//
// Moore outputs : tx_busy, pop_tx, load_data_reg, tx_line_en
// Mealy outputs : tx_frame_load, tx_shift_en (both only fire on a baud_tick)

module uart_tx_ctrl (
    input  logic clk,
    input  logic rst,              // active high, synchronous

    input  logic parity_en,        // CTRL.PARITY_EN
    input  logic baud_tick,        // 1 clk pulse, once per bit time
    input  logic tx_fifo_empty,

    output logic pop_tx,           // TX_FIFO read pointer ++
    output logic load_data_reg,    // DATA_REG <= TX_FIFO.data_out
    output logic tx_frame_load,    // TX_SHIFT_REG <= framed_data
    output logic tx_shift_en,      // TX_SHIFT_REG shifts right, fills with 1
    output logic tx_line_en,       // 1: tx_o follows TX_SHIFT_REG[0], 0: tx_o idles high
    output logic tx_busy
);

    typedef enum logic [2:0] {
        TX_IDLE  = 3'd0,
        TX_FETCH = 3'd1,
        TX_SYNC  = 3'd2,
        TX_SHIFT = 3'd3,
        TX_STOP  = 3'd4
    } tx_state_t;

    tx_state_t  tx_state, tx_next;
    logic [3:0] tx_cnt, tx_cnt_nxt;     // shift ticks done in this frame
    logic [3:0] tx_last;

    // The register shifts once per bit. After the load, Q0 is the start bit.
    //   no parity: start + 8 data       -> Q9 (=1) is the stop bit, last count = 8
    //   parity   : start + 8 data + par -> fill 1 is the stop bit, last count = 9
    assign tx_last = parity_en ? 4'd9 : 4'd8;

    always_ff @(posedge clk) begin
        if (rst) begin
            tx_state <= TX_IDLE;
            tx_cnt   <= 4'd0;
        end else begin
            tx_state <= tx_next;
            tx_cnt   <= tx_cnt_nxt;
        end
    end

    always_comb begin
        tx_next       = tx_state;
        tx_cnt_nxt    = tx_cnt;

        pop_tx        = 1'b0;
        load_data_reg = 1'b0;
        tx_frame_load = 1'b0;
        tx_shift_en   = 1'b0;
        tx_line_en    = 1'b0;
        tx_busy       = 1'b1;

        case (tx_state)
            TX_IDLE: begin
                tx_busy = 1'b0;
                if (!tx_fifo_empty) tx_next = TX_FETCH;
            end

            TX_FETCH: begin
                // TX_FIFO shows its oldest byte on data_out, so pop and load
                // happen in the same clock.
                pop_tx        = 1'b1;
                load_data_reg = 1'b1;
                tx_next       = TX_SYNC;
            end

            TX_SYNC: begin
                // wait for the bit boundary so the start bit gets a full bit time
                if (baud_tick) begin
                    tx_frame_load = 1'b1;
                    tx_cnt_nxt    = 4'd0;
                    tx_next       = TX_SHIFT;
                end
            end

            TX_SHIFT: begin
                tx_line_en = 1'b1;
                if (baud_tick) begin
                    tx_shift_en = 1'b1;
                    if (tx_cnt == tx_last) tx_next = TX_STOP;
                    else                   tx_cnt_nxt = tx_cnt + 4'd1;
                end
            end

            TX_STOP: begin
                tx_line_en = 1'b1;               // Q0 is the stop bit (1) here
                if (baud_tick) tx_next = TX_IDLE;
            end

            default: tx_next = TX_IDLE;
        endcase
    end

endmodule
