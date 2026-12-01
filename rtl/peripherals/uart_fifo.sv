// uart_fifo.sv
// Synchronous FIFO, 8 x 8 by default (AW = 3 -> depth 8).
// First-word-fall-through: data_out always shows the oldest entry, so a
// consumer can read data_out and pop in the same clock.
// data_out is only meaningful while !empty.
// Push when full and pop when empty are ignored.

module uart_fifo #(
    parameter int WIDTH = 8,
    parameter int AW    = 3
) (
    input  logic             clk,
    input  logic             rst,

    input  logic             push,
    input  logic [WIDTH-1:0] data_in,

    input  logic             pop,
    output logic [WIDTH-1:0] data_out,

    output logic             empty,
    output logic             full,
    output logic [AW:0]      count
);

    logic [WIDTH-1:0] mem [0:(1<<AW)-1];
    logic [AW:0]      wptr, rptr;       // one extra bit tells full from empty

    assign empty    = (wptr == rptr);
    assign full     = (wptr[AW-1:0] == rptr[AW-1:0]) && (wptr[AW] != rptr[AW]);
    assign count    = wptr - rptr;
    assign data_out = mem[rptr[AW-1:0]];

    wire do_push = push && !full;
    wire do_pop  = pop  && !empty;

    always_ff @(posedge clk) begin
        if (rst) begin
            wptr <= '0;
            rptr <= '0;
        end else begin
            if (do_push) wptr <= wptr + 1'b1;
            if (do_pop)  rptr <= rptr + 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (do_push) mem[wptr[AW-1:0]] <= data_in;
    end

endmodule
