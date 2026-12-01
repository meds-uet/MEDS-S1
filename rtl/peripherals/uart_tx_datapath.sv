// uart_tx_datapath.sv
// TX datapath: WDATA_REG -> TX_FIFO -> DATA_REG -> parity + framing -> TX_SHIFT_REG -> tx_o
//
// framed_data[9:0] = { parity (or 1), data[7:0], start(0) }
//                      Q9             Q8..Q1      Q0
// TX_SHIFT_REG shifts right and fills with 1, so after the last real bit the
// register outputs 1s (that is the stop bit and the idle level).

module uart_tx_datapath #(
    parameter int FIFO_AW = 3
) (
    input  logic                clk,
    input  logic                rst,

    input  logic                parity_en,

    // from the register block
    input  logic [7:0]          reg_wdata,
    input  logic                push_tx,

    // from uart_tx_ctrl
    input  logic                pop_tx,
    input  logic                load_data_reg,
    input  logic                tx_frame_load,
    input  logic                tx_shift_en,
    input  logic                tx_line_en,

    // to uart_tx_ctrl / registers
    output logic                tx_fifo_empty,
    output logic                tx_fifo_full,
    output logic [FIFO_AW:0]    tx_fifo_count,

    output logic                tx_o
);

    // ---------------- WDATA_REG ----------------
    // captures the bus data every clock; push_tx comes one clock after the
    // write, so the FIFO sees the value that was on the bus during the write.
    logic [7:0] wdata_reg;

    always_ff @(posedge clk) begin
        if (rst) wdata_reg <= 8'h00;
        else     wdata_reg <= reg_wdata;
    end

    // ---------------- TX_FIFO ----------------
    logic [7:0] fifo_data_out;

    uart_fifo #(.WIDTH(8), .AW(FIFO_AW)) u_tx_fifo (
        .clk      (clk),
        .rst      (rst),
        .push     (push_tx),
        .data_in  (wdata_reg),
        .pop      (pop_tx),
        .data_out (fifo_data_out),
        .empty    (tx_fifo_empty),
        .full     (tx_fifo_full),
        .count    (tx_fifo_count)
    );

    // ---------------- DATA_REG ----------------
    logic [7:0] data_reg;

    always_ff @(posedge clk) begin
        if (rst)                data_reg <= 8'h00;
        else if (load_data_reg) data_reg <= fifo_data_out;
    end

    // ---------------- parity + framing (combinational) ----------------
    logic       parity_bit;
    logic [9:0] framed_data;

    assign parity_bit  = ^data_reg;                           // even parity
    assign framed_data = { (parity_en ? parity_bit : 1'b1),   // Q9
                           data_reg,                          // Q8..Q1
                           1'b0 };                            // Q0 = start bit

    // ---------------- TX_SHIFT_REG ----------------
    logic [9:0] tx_shift_reg;

    always_ff @(posedge clk) begin
        if (rst)                 tx_shift_reg <= 10'h3FF;
        else if (tx_frame_load)  tx_shift_reg <= framed_data;
        else if (tx_shift_en)    tx_shift_reg <= {1'b1, tx_shift_reg[9:1]};
    end

    // ---------------- tx_o pin ----------------
    // registered so the pin never sees a glitch from the controller outputs
    always_ff @(posedge clk) begin
        if (rst) tx_o <= 1'b1;
        else     tx_o <= tx_line_en ? tx_shift_reg[0] : 1'b1;
    end

endmodule
