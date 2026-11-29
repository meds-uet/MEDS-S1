// SPDX-License-Identifier: Apache-2.0
//
// tb_meds_s1_spi_core -- unit testbench for the SPI master core.

module tb_meds_s1_spi_core;

    parameter int unsigned WIDTH = 8;
    parameter int unsigned DIV_W = 16;

    localparam int unsigned TIMEOUT_CYCLES = 1000;

    logic clk;
    logic rst_ni;

    logic start_i;
    logic enable_i;
    logic [WIDTH-1:0] tx_data_i;
    logic [DIV_W-1:0] div_i;
    logic cpol_i;
    logic cpha_i;
    logic miso_i;

    logic mosi_o;
    logic sclk_o;
    logic cs_no;
    logic busy_o;
    logic done_o;
    logic [WIDTH-1:0] rx_data_o;

    int unsigned checks = 0;
    int unsigned errors = 0;

    integer mosi_samples;
    integer miso_samples;
    integer i;
    integer test_number;

    logic prev_sclk;
    logic [WIDTH-1:0] expected_tx;
    logic [WIDTH-1:0] expected_rx;

    // DUT
    meds_s1_spi_core #(
        .WIDTH (WIDTH),
        .DIV_W (DIV_W)
    ) dut (
        .clk_i      (clk),
        .rst_ni     (rst_ni),
        .start_i    (start_i),
        .enable_i   (enable_i),
        .tx_data_i  (tx_data_i),
        .div_i      (div_i),
        .cpol_i     (cpol_i),
        .cpha_i     (cpha_i),
        .miso_i     (miso_i),
        .mosi_o     (mosi_o),
        .sclk_o     (sclk_o),
        .cs_no      (cs_no),
        .busy_o     (busy_o),
        .done_o     (done_o),
        .rx_data_o  (rx_data_o)
    );

    // 100 MHz clock
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Waveform dump
    initial begin
        $dumpfile("dump.vcd");
        $dumpvars(0, tb_meds_s1_spi_core);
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
        input logic [WIDTH-1:0] got,
        input logic [WIDTH-1:0] expected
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

    task automatic check_count(
        input string name,
        input integer got,
        input integer expected
    );
        checks++;
        if (got != expected) begin
            errors++;
            $display(
                "FAIL: %s -- got=%0d expected=%0d",
                name, got, expected
            );
        end
    endtask

    // -------------------------------------------------------------------------
    // Reset task
    // -------------------------------------------------------------------------

    task automatic reset_dut;
        begin
            rst_ni = 1'b0;
            start_i = 1'b0;
            enable_i = 1'b1;
            tx_data_i = '0;
            div_i = 1;
            cpol_i = 1'b0;
            cpha_i = 1'b0;
            miso_i = 1'b1;

            repeat (5) @(posedge clk);
            rst_ni = 1'b1;
            repeat (2) @(posedge clk);

            check1("DUT idle after reset", busy_o, 1'b0);
        end
    endtask

    // -------------------------------------------------------------------------
    // SPI transaction task
    //
    // The testbench acts as the SPI slave:
    //   CPHA=0: MISO is sampled on leading edges and changed on trailing edges.
    //   CPHA=1: MISO is sampled on trailing edges and changed on leading edges.
    // -------------------------------------------------------------------------

    task automatic run_spi_test(
        input logic test_cpol,
        input logic test_cpha,
        input logic [DIV_W-1:0] test_div,
        input logic [WIDTH-1:0] test_tx,
        input logic [WIDTH-1:0] test_rx
    );
        begin
            test_number = test_number + 1;

            cpol_i = test_cpol;
            cpha_i = test_cpha;
            div_i = test_div;
            tx_data_i = test_tx;

            expected_tx = test_tx;
            expected_rx = test_rx;

            mosi_samples = 0;
            miso_samples = 0;

            // Preload the first MISO bit before the first sampling edge.
            miso_i = test_rx[WIDTH-1];

            // Start transaction
            @(negedge clk);
            start_i = 1'b1;

            @(negedge clk);
            start_i = 1'b0;

            prev_sclk = sclk_o;
            i = 0;

            while ((done_o !== 1'b1) && (i < TIMEOUT_CYCLES)) begin
                @(negedge clk);

                if (sclk_o !== prev_sclk) begin
                    if (busy_o && !cs_no) begin

                        // Determine whether this is the sampling edge.
                        if (((cpha_i == 1'b0) && (sclk_o != cpol_i)) ||
                            ((cpha_i == 1'b1) && (sclk_o == cpol_i))) begin

                            // Check the MOSI bit transmitted by the DUT.
                            if (mosi_samples < WIDTH) begin
                                check1(
                                    $sformatf(
                                        "Test %0d MOSI bit %0d",
                                        test_number, mosi_samples
                                    ),
                                    mosi_o,
                                    expected_tx[WIDTH-1-mosi_samples]
                                );
                            end

                            mosi_samples++;
                            miso_samples++;
                        end
                        else begin
                            // Prepare the next MISO bit on the opposite edge.
                            if (miso_samples < WIDTH) begin
                                miso_i = test_rx[WIDTH-1-miso_samples];
                            end
                        end
                    end

                    prev_sclk = sclk_o;
                end

                i++;
            end

            // Transaction completion is itself an assertion.
            check1(
                $sformatf("Test %0d transaction completed", test_number),
                done_o,
                1'b1
            );

            // Check received data and sample counts.
            check_data(
                $sformatf("Test %0d received data", test_number),
                rx_data_o,
                expected_rx
            );

            check_count(
                $sformatf("Test %0d MOSI sample count", test_number),
                mosi_samples,
                WIDTH
            );

            check_count(
                $sformatf("Test %0d MISO sample count", test_number),
                miso_samples,
                WIDTH
            );

            $display(
                "Completed SPI mode %0d, DIV=%0d, TX=%h, RX=%h",
                {test_cpol, test_cpha}, test_div, test_tx, test_rx
            );

            // Allow DUT to return to idle.
            repeat (3) @(negedge clk);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main test sequence
    // -------------------------------------------------------------------------

    initial begin
        test_number = 0;
        mosi_samples = 0;
        miso_samples = 0;

        $display("------------------------------------");
        $display("Starting SPI Core Testbench");
        $display("------------------------------------");

        reset_dut();

        // SPI mode 0
        run_spi_test(1'b0, 1'b0, 1, 8'hAD, 8'hA5);

        // SPI mode 1
        run_spi_test(1'b0, 1'b1, 1, 8'hAD, 8'h3C);

        // SPI mode 2
        run_spi_test(1'b1, 1'b0, 1, 8'hAD, 8'h81);

        // SPI mode 3
        run_spi_test(1'b1, 1'b1, 1, 8'hAD, 8'h96);

        // Divider zero should behave as divider one.
        run_spi_test(1'b0, 1'b0, 0, 8'hAD, 8'hFF);

        // Divider four.
        run_spi_test(1'b0, 1'b0, 4, 8'hAD, 8'h00);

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
            $fatal(1, "tb_meds_s1_spi_core failed");
        end
    end

    // Global watchdog
    initial begin
        #200000;
        $fatal(1, "Global simulation timeout");
    end

endmodule
