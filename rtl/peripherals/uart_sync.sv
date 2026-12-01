// uart_sync.sv
// 2-flop synchroniser for rx_i (SYNC FF1 -> SYNC FF2).
// Resets to 1 because the idle level of the line is high.

module uart_sync (
    input  logic clk,
    input  logic rst,
    input  logic rx_i,
    output logic rx_sync
);
    logic ff1;

    always_ff @(posedge clk) begin
        if (rst) begin
            ff1     <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            ff1     <= rx_i;
            rx_sync <= ff1;
        end
    end
endmodule
