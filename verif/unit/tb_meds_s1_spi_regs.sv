// SPDX-License-Identifier: Apache-2.0
//
// tb_meds_s1_spi_regs -- unit testbench for the SPI register file.

module tb_meds_s1_spi_regs;

    localparam int unsigned WIDTH = 8;
    localparam int unsigned DIV_W = 16;
    localparam int unsigned BUS_W = 32;
    localparam int unsigned ADDR_W = 5;

    localparam logic [ADDR_W-1:0] ADDR_CTRL   = 5'h00;
    localparam logic [ADDR_W-1:0] ADDR_DIV    = 5'h04;
    localparam logic [ADDR_W-1:0] ADDR_STATUS = 5'h0C;
    localparam logic [ADDR_W-1:0] ADDR_TXDATA = 5'h14;
    localparam logic [ADDR_W-1:0] ADDR_RXDATA = 5'h18;

    logic clk;
    logic rst_ni;

    logic [ADDR_W-1:0] addr_i;
    logic [BUS_W-1:0] wdata_i;
    logic we_i;
    logic re_i;
    logic [BUS_W-1:0] rdata_o;
    logic irq_o;

    logic enable_o;
    logic cpol_o;
    logic cpha_o;
    logic [DIV_W-1:0] div_o;
    logic [WIDTH-1:0] tx_data_o;
    logic start_o;

    logic [WIDTH-1:0] rx_data_i;
    logic busy_i;
    logic done_i;

    int unsigned checks = 0;
    int unsigned errors = 0;

    meds_s1_spi_regs #(
        .WIDTH       (WIDTH),
        .DIV_W       (DIV_W),
        .BUS_W       (BUS_W),
        .ADDR_W      (ADDR_W),
        .DIV_DEFAULT (100)
    ) dut (
        .clk_i(clk),
        .rst_ni,
        .addr_i,
        .wdata_i,
        .we_i,
        .re_i,
        .rdata_o,
        .irq_o,
        .enable_o,
        .cpol_o,
        .cpha_o,
        .div_o,
        .tx_data_o,
        .start_o,
        .rx_data_i,
        .busy_i,
        .done_i
    );

    // 100 MHz clock
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // -------------------------------------------------------------------------
    // Check helpers
    // -------------------------------------------------------------------------

    task automatic check1(
        input string name,
        input logic got,
        input logic expected
    );
        checks++;
        if (got !== expected) begin
            errors++;
            $display(
                "FAIL: %s -- got=%b expected=%b",
                name, got, expected
            );
        end
    endtask

    task automatic check_data(
        input string name,
        input logic [BUS_W-1:0] got,
        input logic [BUS_W-1:0] expected
    );
        checks++;
        if (got !== expected) begin
            errors++;
            $display(
                "FAIL: %s -- got=0x%h expected=0x%h",
                name, got, expected
            );
        end
    endtask

    // -------------------------------------------------------------------------
    // Register write helper
    // -------------------------------------------------------------------------

    task automatic write_reg(
        input logic [ADDR_W-1:0] address,
        input logic [BUS_W-1:0] data
    );
        begin
            @(negedge clk);
            addr_i = address;
            wdata_i = data;
            we_i = 1'b1;

            @(negedge clk);
            we_i = 1'b0;
        end
    endtask

    // -------------------------------------------------------------------------
    // Main test sequence
    // -------------------------------------------------------------------------

    initial begin
        rst_ni = 1'b0;
        addr_i = '0;
        wdata_i = '0;
        we_i = 1'b0;
        re_i = 1'b0;
        rx_data_i = '0;
        busy_i = 1'b0;
        done_i = 1'b0;

        $display("------------------------------------");
        $display("Starting SPI Register Testbench");
        $display("------------------------------------");

        // Reset
        repeat (5) @(negedge clk);
        rst_ni = 1'b1;
        repeat (2) @(negedge clk);

        check1("ENABLE reset", enable_o, 1'b0);
        check1("CPOL reset", cpol_o, 1'b0);
        check1("CPHA reset", cpha_o, 1'b0);
        check1("IRQ reset", irq_o, 1'b0);
        check1("START reset", start_o, 1'b0);

        check_data("DIV reset", {16'b0, div_o}, 32'd100);
        check_data("TXDATA reset", {24'b0, tx_data_o}, 32'd0);

        addr_i = ADDR_CTRL;
        #1;
        check_data("CTRL reset read", rdata_o, 32'd0);

        addr_i = ADDR_STATUS;
        #1;
        check_data("STATUS reset read", rdata_o, 32'd0);

        addr_i = ADDR_RXDATA;
        #1;
        check_data("RXDATA reset read", rdata_o, 32'd0);

        // CTRL register: enable, IRQ enable, CPOL and CPHA.
        write_reg(ADDR_CTRL, 32'h0000_000F);

        check1("CTRL ENABLE write", enable_o, 1'b1);
        check1("CTRL CPOL write", cpol_o, 1'b1);
        check1("CTRL CPHA write", cpha_o, 1'b1);

        addr_i = ADDR_CTRL;
        #1;
        check_data("CTRL readback", rdata_o, 32'h0000_000F);

        // DIV register.
        write_reg(ADDR_DIV, 32'h0000_0123);

        check_data("DIV write", {16'b0, div_o}, 32'h0000_0123);

        addr_i = ADDR_DIV;
        #1;
        check_data("DIV readback", rdata_o, 32'h0000_0123);

        // TXDATA write while enabled and idle.
        write_reg(ADDR_TXDATA, 32'h0000_00A5);

        check_data("TXDATA accepted", {24'b0, tx_data_o}, 32'h0000_00A5);
        check1("TXDATA generates start", start_o, 1'b1);

        // Start must be a one-cycle pulse.
        @(negedge clk);
        check1("START pulse clears", start_o, 1'b0);

        // TXDATA write while busy must be ignored.
        busy_i = 1'b1;
        write_reg(ADDR_TXDATA, 32'h0000_005A);

        check_data("TXDATA unchanged while busy",
                   {24'b0, tx_data_o}, 32'h0000_00A5);
        check1("No start while busy", start_o, 1'b0);

        busy_i = 1'b0;

        // TXDATA write while disabled updates data but does not start.
        write_reg(ADDR_CTRL, 32'h0000_0000);
        write_reg(ADDR_TXDATA, 32'h0000_003C);

        check_data("TXDATA write while disabled",
                   {24'b0, tx_data_o}, 32'h0000_003C);
        check1("No start while disabled", start_o, 1'b0);

        // STATUS reflects the core busy input.
        busy_i = 1'b1;
        addr_i = ADDR_STATUS;
        #1;
        check_data("STATUS busy bit", rdata_o, 32'h0000_0001);
        busy_i = 1'b0;

        // Complete a frame and capture received data.
        rx_data_i = 8'h96;
        done_i = 1'b1;
        @(negedge clk);
        done_i = 1'b0;

        addr_i = ADDR_RXDATA;
        #1;
        check_data("RXDATA captures received byte", rdata_o, 32'h0000_0096);

        addr_i = ADDR_STATUS;
        #1;
        check_data("RX_READY after completion", rdata_o, 32'h0000_0002);

        // Enable interrupt while RX_READY is set.
        write_reg(ADDR_CTRL, 32'h0000_0002);
        check1("IRQ asserted when enabled and ready", irq_o, 1'b1);

        // Reading RXDATA with re_i clears RX_READY.
        @(negedge clk);
        addr_i = ADDR_RXDATA;
        re_i = 1'b1;

        @(negedge clk);
        re_i = 1'b0;

        addr_i = ADDR_STATUS;
        #1;
        check_data("RX_READY clears after read", rdata_o, 32'h0000_0000);
        check1("IRQ clears after RX read", irq_o, 1'b0);

        // Completion must win over an RXDATA read in the same cycle.
        @(negedge clk);
        addr_i = ADDR_RXDATA;
        re_i = 1'b1;
        rx_data_i = 8'hE7;
        done_i = 1'b1;

        @(negedge clk);
        re_i = 1'b0;
        done_i = 1'b0;

        addr_i = ADDR_RXDATA;
        #1;
        check_data("RXDATA simultaneous completion/read",
                   rdata_o, 32'h0000_00E7);

        addr_i = ADDR_STATUS;
        #1;
        check_data("RX_READY set wins over clear",
                   rdata_o, 32'h0000_0002);

        check1("IRQ remains asserted after simultaneous event",
               irq_o, 1'b1);

        // Writing a read-only register must have no effect.
        write_reg(ADDR_STATUS, 32'hFFFF_FFFF);

        addr_i = ADDR_STATUS;
        #1;
        check_data("STATUS ignores writes", rdata_o, 32'h0000_0002);

        // Unmapped reads return zero.
        addr_i = 5'h08;
        #1;
        check_data("Unmapped address reads zero", rdata_o, 32'h0000_0000);

        $display("------------------------------------");

        if (errors == 0) begin
            $display("=== PASS : %0d checks ===", checks);
            $finish;
        end
        else begin
            $display(
                "=== FAIL : %0d errors of %0d checks ===",
                errors, checks
            );
            $fatal(1, "tb_meds_s1_spi_regs failed");
        end
    end

    // Global watchdog
    initial begin
        #200000;
        $fatal(1, "Global simulation timeout");
    end

endmodule
