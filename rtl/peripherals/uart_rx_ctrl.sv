// uart_rx_ctrl.sv
// RX controller FSM, built from RX_CONTROLLER.drawio
//
//   RX_IDLE --rx_sync==0--> RX_START --bit_done--> RX_DATA
//   RX_START --sample_en && rx_sync--> RX_IDLE           (start bit glitch)
//   RX_DATA  --sample_en && byte_done--> RX_DWAIT
//   RX_DWAIT --bit_done && parity_en--> RX_PARITY --bit_done--> RX_STOP
//   RX_DWAIT --bit_done && !parity_en-----------------------> RX_STOP
//   RX_STOP  --bit_done--> RX_IDLE        (frame accepted or dropped here)
//
// sample_en and bit_done must be ONE-clock pulses (see uart_rx_datapath).
// Moore : rx_active, bit_cnt_clr
// Mealy : everything else (needs sample_en / bit_done)

module uart_rx_ctrl (
    input  logic clk,
    input  logic rst,              // active high, synchronous

    input  logic parity_en,

    // from uart_rx_datapath
    input  logic rx_sync,          // synchronised rx line
    input  logic sample_en,        // pulse, middle of a bit (count == 8)
    input  logic bit_done,         // pulse, end of a bit    (count == 15)
    input  logic byte_done,        // bit_cnt == 7
    input  logic parity_ok,
    input  logic stop_ok,
    input  logic rx_fifo_full,

    // to uart_rx_datapath
    output logic rx_active,        // sample counter runs (cnt_en = tick_16x & rx_active)
    output logic rx_shift_en,
    output logic bit_cnt_en,
    output logic bit_cnt_clr,
    output logic rx_par_cap,
    output logic rx_stop_cap,
    output logic rx_data_ld,
    output logic rx_fifo_wr,

    // one-clock event pulses for the STATUS/ERR registers (not in the diagram)
    output logic parity_err_p,
    output logic frame_err_p,
    output logic overrun_err_p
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

    always_ff @(posedge clk) begin
        if (rst) rx_state <= RX_IDLE;
        else     rx_state <= rx_next;
    end

    logic frame_ok;
    assign frame_ok = stop_ok && (!parity_en || parity_ok);

    always_comb begin
        rx_next       = rx_state;

        rx_active     = 1'b1;
        rx_shift_en   = 1'b0;
        bit_cnt_en    = 1'b0;
        bit_cnt_clr   = 1'b0;
        rx_par_cap    = 1'b0;
        rx_stop_cap   = 1'b0;
        rx_data_ld    = 1'b0;
        rx_fifo_wr    = 1'b0;
        parity_err_p  = 1'b0;
        frame_err_p   = 1'b0;
        overrun_err_p = 1'b0;

        case (rx_state)
            RX_IDLE: begin
                rx_active   = 1'b0;
                bit_cnt_clr = 1'b1;
                if (rx_sync == 1'b0) rx_next = RX_START;
            end

            RX_START: begin
                if (sample_en && rx_sync) rx_next = RX_IDLE;   // glitch
                else if (bit_done)        rx_next = RX_DATA;
            end

            RX_DATA: begin
                if (sample_en) begin
                    rx_shift_en = 1'b1;
                    bit_cnt_en  = 1'b1;
                    if (byte_done) rx_next = RX_DWAIT;
                end
            end

            RX_DWAIT: begin
                if (bit_done) begin
                    if (parity_en) rx_next = RX_PARITY;
                    else           rx_next = RX_STOP;
                end
            end

            RX_PARITY: begin
                if (sample_en) rx_par_cap = 1'b1;
                if (bit_done)  rx_next    = RX_STOP;
            end

            RX_STOP: begin
                if (sample_en) rx_stop_cap = 1'b1;
                if (bit_done) begin
                    // rx_stop_bit / rx_parity_bit were captured at the mid-bit
                    // pulses, so stop_ok / parity_ok are valid here.
                    if (frame_ok && !rx_fifo_full) begin
                        rx_data_ld = 1'b1;
                        rx_fifo_wr = 1'b1;
                    end
                    if (!stop_ok)                    frame_err_p   = 1'b1;
                    if (parity_en && !parity_ok)     parity_err_p  = 1'b1;
                    if (frame_ok && rx_fifo_full)    overrun_err_p = 1'b1;
                    rx_next = RX_IDLE;
                end
            end

            default: rx_next = RX_IDLE;
        endcase
    end

endmodule
