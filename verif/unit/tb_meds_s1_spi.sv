// SPDX-License-Identifier: Apache-2.0
//
// tb_meds_s1_spi -- integration test for the complete SPI peripheral.

module tb_meds_s1_spi;

    localparam int unsigned WIDTH  = 8;
    localparam int unsigned DIV_W  = 16;
    localparam int unsigned BUS_W  = 32;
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

    logic sclk_o;
    logic mosi_o;
    logic miso_i;
    logic cs_no;

    int unsigned checks = 0;
    int unsigned errors = 0;

    meds_s1_spi #(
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
        .sclk_o,
        .mosi_o,
        .miso_i,
        .cs_no
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic check1(
        input string name,
        input logic got,
        input logic expected
    );
        checks++;
        if (got !== expected) begin
            errors++;
            $display("FAIL: %s -- got=%b expected=%b",
                     name, got, expected);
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
            $display("FAIL: %s -- got=0x%08h expected=0x%08h",
                     name, got, expected);
        end
    endtask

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

    task automatic read_reg(
        input logic [ADDR_W-1:0] address,
        output logic [BUS_W-1:0] data
    );
        begin
            @(negedge clk);
            addr_i = address;
            #1;
            data = rdata_o;
        end
    endtask

    // Emulate an SPI Mode 0 slave.
    // The slave presents each MISO bit before the master's leading edge.
    task automatic spi_slave_mode0(
        input logic [WIDTH-1:0] slave_data,
        input logic [WIDTH-1:0] expected_master_data
    );
        integer i;
        begin
            wait (cs_no == 1'b0);

            // First bit must be ready before the first rising SCLK edge.
            miso_i = slave_data[WIDTH-1];

            for (i = 0; i < WIDTH; i++) begin
                @(posedge sclk_o);

                checks++;
                if (mosi_o !== expected_master_data[WIDTH-1-i]) begin
                    errors++;
                    $display(
                        "FAIL: MOSI bit %0d -- got=%b expected=%b",
                        i, mosi_o, expected_master_data[WIDTH-1-i]
                    );
                end

                // Mode 0: change MISO on the falling/trailing edge.
                @(negedge sclk_o);

                if (i < WIDTH-1)
                    miso_i = slave_data[WIDTH-2-i];
            end
        end
    endtask

    logic [BUS_W-1:0] read_value;

    initial begin
        rst_ni  = 1'b0;
        addr_i  = '0;
        wdata_i = '0;
        we_i    = 1'b0;
        re_i    = 1'b0;
        miso_i  = 1'b0;

        $display("------------------------------------");
        $display("Starting SPI Integration Testbench");
        $display("------------------------------------");

        repeat (5) @(negedge clk);
        rst_ni = 1'b1;
        repeat (2) @(negedge clk);

        check1("CS inactive after reset", cs_no, 1'b1);
        check1("SCLK idle after reset", sclk_o, 1'b0);
        check1("IRQ inactive after reset", irq_o, 1'b0);

        // Enable SPI and its receive interrupt. Select Mode 0.
        write_reg(ADDR_CTRL, 32'h0000_0003);

        read_reg(ADDR_CTRL, read_value);
        check_data("CTRL configuration readback",
                   read_value, 32'h0000_0003);

        // Divider = 1 gives one system clock per SCLK half-period.
        write_reg(ADDR_DIV, 32'h0000_0001);

        read_reg(ADDR_DIV, read_value);
        check_data("DIV configuration readback",
                   read_value, 32'h0000_0001);

        // Launch a real transfer. Slave returns 0x96.
        fork
            spi_slave_mode0(8'h96, 8'hA5);
            write_reg(ADDR_TXDATA, 32'h0000_00A5);
        join

        // Wait for the core to finish and the register file to capture RX.
        wait (cs_no == 1'b1);
        repeat (2) @(negedge clk);

        check1("CS returns inactive after transfer", cs_no, 1'b1);
        check1("SCLK returns to Mode 0 idle", sclk_o, 1'b0);
        check1("IRQ asserts after received data", irq_o, 1'b1);

        read_reg(ADDR_STATUS, read_value);
        check_data("STATUS reports RX_READY",
                   read_value, 32'h0000_0002);

        read_reg(ADDR_RXDATA, read_value);
        check_data("RXDATA contains slave byte",
                   read_value, 32'h0000_0096);

        // Reading RXDATA with re_i asserted clears RX_READY.
        @(negedge clk);
        addr_i = ADDR_RXDATA;
        re_i = 1'b1;

        @(negedge clk);
        re_i = 1'b0;

        read_reg(ADDR_STATUS, read_value);
        check_data("RX_READY clears after RXDATA read",
                   read_value, 32'h0000_0000);

        check1("IRQ clears after RXDATA read", irq_o, 1'b0);

        // Confirm that the peripheral remains idle.
        check1("Peripheral idle after transaction", cs_no, 1'b1);

        $display("------------------------------------");

        if (errors == 0) begin
            $display("=== PASS : %0d checks ===", checks);
            $finish;
        end
        else begin
            $display("=== FAIL : %0d errors of %0d checks ===",
                     errors, checks);
            $fatal(1, "tb_meds_s1_spi failed");
        end
    end

    initial begin
        #200000;
        $fatal(1, "Global simulation timeout");
    end

endmodule
