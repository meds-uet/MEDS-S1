// uart_rx_datapath.sv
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

module uart_rx_datapath #(
    parameter int FIFO_AW = 3
) (
    input  logic                clk,
    input  logic                rst,

    input  logic                rx_i,
    input  logic                tick_16x,
    input  logic                parity_en,

    // from uart_rx_ctrl
    input  logic                rx_active,
    input  logic                rx_shift_en,
    input  logic                bit_cnt_en,
    input  logic                bit_cnt_clr,
    input  logic                rx_par_cap,
    input  logic                rx_stop_cap,
    input  logic                rx_data_ld,
    input  logic                rx_fifo_wr,

    // to uart_rx_ctrl
    output logic                rx_sync,
    output logic                sample_en,
    output logic                bit_done,
    output logic                byte_done,
    output logic                parity_ok,
    output logic                stop_ok,
    output logic                rx_fifo_full,

    // register block side (RDATA)
    input  logic                pop_rx,
    output logic [7:0]          rx_rdata,
    output logic                rx_fifo_empty,
    output logic [FIFO_AW:0]    rx_fifo_count
);

    // ---------------- SYNC 2FF CDC ----------------
    uart_sync u_sync (
        .clk     (clk),
        .rst     (rst),
        .rx_i    (rx_i),
        .rx_sync (rx_sync)
    );

    // ---------------- sample_cnt_reg (4 bit) ----------------
    logic [3:0] sample_cnt;
    logic       cnt_en;

    assign cnt_en = tick_16x & rx_active;

    always_ff @(posedge clk) begin
        if (rst || !rx_active)  sample_cnt <= 4'd0;      // idle: always start from 0
        else if (cnt_en)        sample_cnt <= (sample_cnt == 4'd15) ? 4'd0
                                                                    : sample_cnt + 4'd1;
    end

    assign sample_en = cnt_en && (sample_cnt == 4'd8);
    assign bit_done  = cnt_en && (sample_cnt == 4'd15);

    // ---------------- rx_shift_reg (8 bit, LSB first) ----------------
    logic [7:0] rx_shift_reg;
    logic       sampled_bit;

    assign sampled_bit = rx_sync;

    always_ff @(posedge clk) begin
        if (rst)              rx_shift_reg <= 8'h00;
        else if (rx_shift_en) rx_shift_reg <= {sampled_bit, rx_shift_reg[7:1]};
    end

    // ---------------- bit_cnt_reg (3 bit) ----------------
    logic [2:0] bit_cnt;

    always_ff @(posedge clk) begin
        if (rst || bit_cnt_clr) bit_cnt <= 3'd0;
        else if (bit_cnt_en)    bit_cnt <= bit_cnt + 3'd1;
    end

    assign byte_done = (bit_cnt == 3'd7);

    // ---------------- parity / stop capture and compare ----------------
    logic rx_parity_bit, rx_stop_bit;
    logic parity_bit;

    always_ff @(posedge clk) begin
        if (rst) begin
            rx_parity_bit <= 1'b0;
            rx_stop_bit   <= 1'b0;
        end else begin
            if (rx_par_cap)  rx_parity_bit <= sampled_bit;
            if (rx_stop_cap) rx_stop_bit   <= sampled_bit;
        end
    end

    assign parity_bit = ^rx_shift_reg;                   // even parity of the received byte
    assign parity_ok  = (parity_bit == rx_parity_bit);
    assign stop_ok    = (rx_stop_bit == 1'b1);

    // ---------------- RX_DATA_REG and RX_FIFO ----------------
    logic [7:0] rx_data_reg;
    logic       rx_fifo_wr_q;

    always_ff @(posedge clk) begin
        if (rst) begin
            rx_data_reg  <= 8'h00;
            rx_fifo_wr_q <= 1'b0;
        end else begin
            if (rx_data_ld) rx_data_reg <= rx_shift_reg;
            // rx_data_ld and rx_fifo_wr come in the same clock, so the FIFO
            // write is delayed by one clock to see the new RX_DATA_REG value.
            rx_fifo_wr_q <= rx_fifo_wr;
        end
    end

    uart_fifo #(.WIDTH(8), .AW(FIFO_AW)) u_rx_fifo (
        .clk      (clk),
        .rst      (rst),
        .push     (rx_fifo_wr_q),
        .data_in  (rx_data_reg),
        .pop      (pop_rx),
        .data_out (rx_rdata),
        .empty    (rx_fifo_empty),
        .full     (rx_fifo_full),
        .count    (rx_fifo_count)
    );

endmodule
