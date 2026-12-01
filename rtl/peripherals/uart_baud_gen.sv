// uart_baud_gen.sv
// Baud rate generator, from the two "BAUD_RATE_GENERATOR" blocks in the datapath.
//
//   1) tick_16x : DIVISOR_REG / 16-bit BAUD_CNT_REG / CNT == DIVISOR / BAUD_TICK_REG
//   2) baud_tick: 4-bit BAUD_CNT_REG counting tick_16x / CNT == 15 / BAUD_TICK_REG
//
// tick_16x period = (DIVISOR + 1) clocks
// baud rate       = CLK_HZ / (16 * (DIVISOR + 1))
// Both ticks are exactly one clock wide.

module uart_baud_gen #(
    parameter int CLK_HZ = 100_000_000,
    parameter int BAUD   = 115_200
) (
    input  logic        clk,
    input  logic        rst,

    input  logic        ctrl_we,         // CTRL register write
    input  logic [15:0] ctrl_ncox,       // new divisor (CTRL.NCO)
    output logic [15:0] divisor_rd,      // read back for the CTRL register

    output logic        tick_16x,
    output logic        baud_tick
);

    // rounded divisor for the default baud rate
    localparam int DEFAULT_DIV = ((CLK_HZ + 8 * BAUD) / (16 * BAUD)) - 1;

    // ---------------- DIVISOR_REG ----------------
    logic [15:0] divisor_reg;

    always_ff @(posedge clk) begin
        if (rst)          divisor_reg <= 16'(DEFAULT_DIV);
        else if (ctrl_we) divisor_reg <= ctrl_ncox;
    end
    assign divisor_rd = divisor_reg;

    // ---------------- 16x tick ----------------
    logic [15:0] cnt16;
    logic        match16;

    assign match16 = (cnt16 == divisor_reg);

    always_ff @(posedge clk) begin
        if (rst || ctrl_we) begin
            // a divisor change restarts the counter, otherwise a smaller
            // divisor would not be hit until the counter wraps
            cnt16    <= 16'd0;
            tick_16x <= 1'b0;
        end else begin
            tick_16x <= match16;
            cnt16    <= match16 ? 16'd0 : cnt16 + 16'd1;
        end
    end

    // ---------------- bit tick (divide tick_16x by 16) ----------------
    logic [3:0] cnt4;
    logic       match4;

    assign match4 = (cnt4 == 4'd15);

    always_ff @(posedge clk) begin
        if (rst || ctrl_we) begin
            cnt4      <= 4'd0;
            baud_tick <= 1'b0;
        end else begin
            baud_tick <= tick_16x && match4;       // 1 clk pulse
            if (tick_16x) cnt4 <= match4 ? 4'd0 : cnt4 + 4'd1;
        end
    end

endmodule
