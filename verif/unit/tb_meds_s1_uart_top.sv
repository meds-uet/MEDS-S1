// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_meds_s1_uart_top.sv  -  self-checking testbench for meds_s1_uart_top
//
//  T1  register reset values, byte strobes, reserved offsets
//  T2  loopback, no parity,  divisor 1
//  T3  loopback, even parity, divisor 1
//  T4  loopback, even parity, divisor 3
//  T5  TX FIFO full / dropped write
//  T6  tx_o waveform decoded bit by bit (start width, data, parity, stop)
//  T7  RX: good frames, parity error, frame error, glitch rejection, recovery
//  T8  RX: bit time +/-1.6 percent
//  T9  RX: back-to-back frames, FIFO overrun, W1C error flags
//
// Every FSM state change is written to fsm_arcs.log so scripts/check_arcs.py can
// compare it with the arcs drawn in the two controller diagrams (that script is
// not in this repository yet).
//
// run:  make test-unit TB=meds_s1_uart_top
//
// No `timescale: every delay here is written in clock units (one clock = 10
// time units), so the testbench behaves the same whatever the simulator's
// default unit is, and it matches the other unit testbenches.

module tb_meds_s1_uart_top;

    localparam int CLK_HZ = 100_000_000;
    localparam int BAUD   = 115_200;

    localparam logic [7:0] A_CTRL   = 8'h00;
    localparam logic [7:0] A_STATUS = 8'h04;
    localparam logic [7:0] A_ERR    = 8'h08;
    localparam logic [7:0] A_LVL    = 8'h0C;
    localparam logic [7:0] A_RDATA  = 8'h10;
    localparam logic [7:0] A_WDATA  = 8'h14;

    // ---------------- clock / reset ----------------
    logic clk = 1'b0;
    logic aresetn = 1'b0;
    // The monitors below must not read aresetn as data: the DUT uses it as an
    // asynchronous reset, and mixing both uses of one net is a lint error.  This
    // flag is set by the reset sequence at the same moment instead.
    logic out_of_reset = 1'b0;
    initial forever #5 clk = ~clk;

    // ---------------- AXI4-Lite signals ----------------
    logic [7:0]  awaddr = 8'd0;
    logic        awvalid = 1'b0;
    logic        awready;
    logic [31:0] wdata = 32'd0;
    logic [3:0]  wstrb = 4'd0;
    logic        wvalid = 1'b0;
    logic        wready;
    logic [1:0]  bresp;
    logic        bvalid;
    logic        bready = 1'b1;
    logic [7:0]  araddr = 8'd0;
    logic        arvalid = 1'b0;
    logic        arready;
    logic [31:0] rdata;
    logic [1:0]  rresp;
    logic        rvalid;
    logic        rready = 1'b1;

    // ---------------- serial pins ----------------
    logic tb_rx    = 1'b1;
    logic loop_en  = 1'b1;
    logic tx_o;
    logic rx_i;

    assign rx_i = loop_en ? tx_o : tb_rx;

    meds_s1_uart_top #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) dut (
        .clk_i            (clk),
        .rst_ni           (aresetn),
        .s_axi_awaddr_i   (awaddr),
        .s_axi_awvalid_i  (awvalid),
        .s_axi_awready_o  (awready),
        .s_axi_wdata_i    (wdata),
        .s_axi_wstrb_i    (wstrb),
        .s_axi_wvalid_i   (wvalid),
        .s_axi_wready_o   (wready),
        .s_axi_bresp_o    (bresp),
        .s_axi_bvalid_o   (bvalid),
        .s_axi_bready_i   (bready),
        .s_axi_araddr_i   (araddr),
        .s_axi_arvalid_i  (arvalid),
        .s_axi_arready_o  (arready),
        .s_axi_rdata_o    (rdata),
        .s_axi_rresp_o    (rresp),
        .s_axi_rvalid_o   (rvalid),
        .s_axi_rready_i   (rready),
        .rx_i             (rx_i),
        .tx_o             (tx_o)
    );

    // ---------------- bookkeeping ----------------
    int errors = 0;
    int checks = 0;

    task automatic check(input bit cond, input string msg);
        begin
            checks++;
            if (!cond) begin
                errors++;
                $display("[%0t] FAIL: %s", $time, msg);
            end
        end
    endtask

    task automatic wait_clks(input int n);
        begin
            repeat (n) @(posedge clk);
            #1;
        end
    endtask

    // ---------------- AXI4-Lite master tasks ----------------
    task automatic axi_write(input [7:0] a, input [31:0] d, input [3:0] s);
        begin
            @(posedge clk); #1;
            awaddr = a; wdata = d; wstrb = s; awvalid = 1'b1; wvalid = 1'b1;
            @(posedge clk);
            while (!(awready && wready)) @(posedge clk);
            #1; awvalid = 1'b0; wvalid = 1'b0;
            @(posedge clk);
            while (!bvalid) @(posedge clk);
        end
    endtask

    task automatic axi_read(input [7:0] a, output [31:0] d);
        begin
            @(posedge clk); #1;
            araddr = a; arvalid = 1'b1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            #1; arvalid = 1'b0;
            @(posedge clk);
            while (!rvalid) @(posedge clk);
            d = rdata;
        end
    endtask

    // ---------------- helpers ----------------
    task automatic set_cfg(input int div, input bit par);
        logic [31:0] r;
        begin
            axi_write(A_CTRL, {div[15:0], 15'd0, par}, 4'hF);
            axi_read (A_CTRL, r);
            check(r == {div[15:0], 15'd0, par}, "CTRL read-back after set_cfg");
            wait_clks(4);
        end
    endtask

    function automatic [7:0] pat(input int i);
        begin
            case (i)
                0: pat = 8'h00;
                1: pat = 8'hFF;
                2: pat = 8'h55;
                3: pat = 8'hAA;
                default: pat = 8'((i * 73 + 29) ^ (i * i));
            endcase
        end
    endfunction

    // bit-banged serial source for the RX tests
    task automatic send_serial(input [7:0] b, input bit use_par, input bit bad_par,
                               input bit bad_stop, input int bitclk, input int idle_bits);
        int i;
        begin
            tb_rx = 1'b0;                          wait_clks(bitclk);
            for (i = 0; i < 8; i++) begin
                tb_rx = b[i];                      wait_clks(bitclk);
            end
            if (use_par) begin
                tb_rx = (^b) ^ bad_par;            wait_clks(bitclk);
            end
            tb_rx = bad_stop ? 1'b0 : 1'b1;        wait_clks(bitclk);
            tb_rx = 1'b1;
            if (idle_bits > 0) wait_clks(bitclk * idle_bits);
        end
    endtask

    // push n bytes through TX and read them back, polling STATUS
    task automatic loopback_run(input int n, input int seed);
        int          sent, got, guard;
        logic [31:0] st, r;
        logic [7:0]  expd [0:63];
        begin
            sent = 0; got = 0; guard = 0;
            while (got < n && guard < 200000) begin
                axi_read(A_STATUS, st);
                if (sent < n && !st[1]) begin
                    expd[sent] = pat(sent + seed);
                    axi_write(A_WDATA, {24'd0, expd[sent]}, 4'hF);
                    sent++;
                end
                if (!st[2]) begin
                    axi_read(A_RDATA, r);
                    check(r[7:0] == expd[got], "loopback data mismatch");
                    if (r[7:0] != expd[got])
                        $display("   byte %0d: got %02h expected %02h", got, r[7:0], expd[got]);
                    got++;
                end
                guard++;
            end
            check(got == n, "loopback: not all bytes came back");
        end
    endtask

    // wait until the RX FIFO holds at least n bytes (or time out)
    task automatic wait_rx_level(input int n, input int max_clks);
        logic [31:0] r;
        int          t;
        begin
            t = 0;
            r = 0;
            while (t < max_clks) begin
                axi_read(A_LVL, r);
                if (r[11:8] >= n) t = max_clks;
                else begin wait_clks(8); t += 8; end
            end
        end
    endtask

    task automatic read_byte_expect(input [7:0] e, input string msg);
        logic [31:0] r, st;
        begin
            axi_read(A_STATUS, st);
            check(!st[2], {msg, ": RX FIFO unexpectedly empty"});
            axi_read(A_RDATA, r);
            check(r[7:0] == e, {msg, ": wrong byte"});
            if (r[7:0] != e) $display("   got %02h expected %02h", r[7:0], e);
        end
    endtask

    task automatic expect_rx_empty(input string msg);
        logic [31:0] st;
        begin
            axi_read(A_STATUS, st);
            check(st[2], {msg, ": RX FIFO should be empty"});
        end
    endtask

    task automatic expect_err(input [2:0] e, input string msg);
        logic [31:0] r;
        begin
            axi_read(A_ERR, r);
            check(r[2:0] == e, msg);
            if (r[2:0] != e) $display("   ERR = %03b expected %03b", r[2:0], e);
        end
    endtask

    // ---------------- tx_o monitors (time based, independent of the DUT) ----------------
    int  mon_start_clks;
    task automatic mon_tx_start_width;
        time t0;
        begin
            @(negedge tx_o); t0 = $time;
            @(posedge tx_o);
            mon_start_clks = int'(($time - t0) / 10);
        end
    endtask

    task automatic mon_tx_decode(input int bitclk, input bit use_par,
                                 output [7:0] b, output bit par_bit, output bit stop_bit,
                                 output bit start_bit);
        int i;
        begin
            @(negedge tx_o);
            #(bitclk * 10 / 2);          start_bit = tx_o;
            for (i = 0; i < 8; i++) begin
                #(bitclk * 10);          b[i] = tx_o;
            end
            par_bit = 1'b0;
            if (use_par) begin
                #(bitclk * 10);          par_bit = tx_o;
            end
            #(bitclk * 10);              stop_bit = tx_o;
        end
    endtask

    // clocks between two consecutive baud_tick pulses
    task automatic measure_baud_period(output int clks);
        int c;
        bit fin;
        begin
            @(posedge dut.baud_tick);
            c = 0; fin = 1'b0;
            while (!fin) begin
                @(posedge clk); #1; c++;
                if (dut.baud_tick) fin = 1'b1;
            end
            clks = c;
        end
    endtask

    // clocks between two consecutive tick_16x pulses
    task automatic measure_tick16_period(output int clks);
        int c;
        bit fin;
        begin
            @(posedge dut.tick_16x);
            c = 0; fin = 1'b0;
            while (!fin) begin
                @(posedge clk); #1; c++;
                if (dut.tick_16x) fin = 1'b1;
            end
            clks = c;
        end
    endtask

    // length of the low part of a frame and the idle gap before the next frame
    // (data must be 0x00 so the line stays low from the start bit to the last data/parity bit)
    task automatic mon_frame_timing(output int low_clks, output int gap_clks);
        time t_fall1, t_rise, t_fall2;
        begin
            @(negedge tx_o); t_fall1 = $time;
            @(posedge tx_o); t_rise  = $time;
            @(negedge tx_o); t_fall2 = $time;
            low_clks = int'((t_rise  - t_fall1) / 10);
            gap_clks = int'((t_fall2 - t_rise ) / 10);
        end
    endtask

    // count start bits (falling edges) when only 0xFF is sent and parity is off
    // falls only ever counts up; a test notes falls_base when it starts and
    // compares the difference, so the counter has a single driver.
    int   falls      = 0;
    int   falls_base = 0;
    logic tx_q       = 1'b1;

    always_ff @(posedge clk) begin
        tx_q <= tx_o;
        if (out_of_reset && tx_q && !tx_o) falls <= falls + 1;
    end

    // ---------------- FSM arc logger ----------------
    integer arcf;
    logic [2:0] txs_q, rxs_q;
    initial arcf = $fopen("fsm_arcs.log", "w");
    always_ff @(posedge clk) begin
        if (out_of_reset) begin
            $fwrite(arcf, "TX %0d %0d\n", txs_q, dut.u_tx_ctrl.tx_state);
            $fwrite(arcf, "RX %0d %0d\n", rxs_q, dut.u_rx_ctrl.rx_state);
        end
        txs_q <= dut.u_tx_ctrl.tx_state;
        rxs_q <= dut.u_rx_ctrl.rx_state;
    end

    // ---------------- watchdog ----------------
    initial begin
        #60_000_000;
        $display("TIMEOUT");
        $fatal(1, "tb_meds_s1_uart_top timed out");
    end

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("uart.vcd");
            $dumpvars(0, tb_meds_s1_uart_top);
        end
    end

    // =====================================================================
    //  tests
    // =====================================================================
    logic [31:0] r, st;
    logic [7:0]  mb;
    bit          mpar, mstop, mstart, idle_seen;
    int          i, k;
    int          per, low_c, gap_c, lat_c;
    time         t_push, t_start;

    initial begin
        // ---------------- reset ----------------
        aresetn = 1'b0;
        wait_clks(5);
        aresetn = 1'b1;
        out_of_reset = 1'b1;
        wait_clks(5);

        // ---------------- T0 ----------------
        $display("T0 default baud rate (divisor 53 -> 16x tick every 54 clocks)");
        measure_tick16_period(per);
        check(per == 54, "default tick_16x period is DIVISOR+1 = 54 clocks");
        measure_baud_period(per);
        check(per == 864, "default baud_tick period is 16 * 54 = 864 clocks");
        if (per != 864) $display("   baud_tick period: %0d", per);

        // ---------------- T1 ----------------
        $display("T1 register reset values");
        axi_read(A_STATUS, r);  check(r == 32'h0000_0005, "STATUS after reset = TX_EMPTY | RX_EMPTY");
        axi_read(A_CTRL, r);    check(r == {16'd53, 16'd0}, "CTRL after reset = default divisor 53 (100 MHz / 115200)");
        axi_read(A_ERR, r);     check(r == 32'd0, "ERR after reset");
        axi_read(A_LVL, r);     check(r == 32'd0, "FIFO_LVL after reset");
        axi_read(8'h18, r);     check(r == 32'd0, "reserved 0x18 reads 0");
        axi_read(8'h1C, r);     check(r == 32'd0, "reserved 0x1C reads 0");
        axi_read(A_WDATA, r);   check(r == 32'd0, "WDATA reads 0");
        axi_read(A_RDATA, r);   check(r == 32'd0, "RDATA on empty FIFO reads 0");
        // byte strobes: only byte 0 -> parity changes, divisor must stay
        axi_write(A_CTRL, 32'hFFFF_FF01, 4'b0001);
        axi_read (A_CTRL, r);   check(r == {16'd53, 15'd0, 1'b1}, "CTRL byte-0 strobe only touches PARITY_EN");
        // only byte 2 -> divisor low byte changes
        axi_write(A_CTRL, 32'h00AB_0000, 4'b0100);
        axi_read (A_CTRL, r);   check(r == {8'd0, 8'hAB, 15'd0, 1'b1}, "CTRL byte-2 strobe only touches NCO[7:0]");
        // writes to read-only offsets are ignored
        axi_write(A_STATUS, 32'hFFFF_FFFF, 4'hF);
        axi_write(A_RDATA,  32'hFFFF_FFFF, 4'hF);
        axi_read (A_STATUS, r); check(r == 32'h5, "STATUS ignores writes");

        // ---------------- T2 ----------------
        $display("T2 loopback, no parity, divisor 1");
        set_cfg(1, 1'b0);
        loopback_run(24, 0);
        expect_err(3'b000, "T2 no error flags");

        // ---------------- T3 ----------------
        $display("T3 loopback, even parity, divisor 1");
        set_cfg(1, 1'b1);
        loopback_run(24, 100);
        expect_err(3'b000, "T3 no error flags");

        // ---------------- T4 ----------------
        $display("T4 loopback, even parity, divisor 3");
        set_cfg(3, 1'b1);
        loopback_run(10, 200);
        expect_err(3'b000, "T4 no error flags");

        // ---------------- T5 ----------------
        $display("T5 TX FIFO full, extra write dropped");
        loop_en = 1'b0;                       // keep RX out of this test
        set_cfg(1, 1'b0);
        falls_base = falls;
        for (i = 0; i < 10; i++) axi_write(A_WDATA, 32'h0000_00FF, 4'hF);
        axi_read(A_STATUS, st);
        check(st[1], "TX_FULL set after 10 quick writes");
        axi_read(A_LVL, r);
        check(r[3:0] == 4'd8, "TX level is 8 when full");
        idle_seen = 1'b0;
        while (!idle_seen) begin
            wait_clks(100);
            axi_read(A_STATUS, st);
            if (st[0] && !st[4]) idle_seen = 1'b1;
        end
        wait_clks(100);
        check(falls - falls_base == 9, "9 frames sent: 1 in the shifter + 8 in the FIFO, the 10th write was dropped");
        if (falls - falls_base != 9) $display("   frames seen: %0d", falls - falls_base);

        // ---------------- T6 ----------------
        $display("T6 tx_o waveform");
        for (k = 0; k < 2; k++) begin
            set_cfg(1, k[0]);
            fork
                mon_tx_start_width;
                mon_tx_decode(32, k[0], mb, mpar, mstop, mstart);
                begin
                    wait_clks(20);
                    axi_write(A_WDATA, 32'h0000_00A5, 4'hF);
                end
            join
            check(mstart == 1'b0,   "start bit is 0");
            check(mb == 8'hA5,      "data bits LSB first");
            check(mstop == 1'b1,    "stop bit is 1");
            if (k == 1) check(mpar == (^8'hA5), "even parity bit");
            check(mon_start_clks == 32, "start bit lasts exactly 16*(div+1) clocks");
            if (mon_start_clks != 32) $display("   start bit clocks: %0d", mon_start_clks);
            wait_clks(400);
        end
        set_cfg(1, 1'b1);
        fork
            mon_tx_decode(32, 1'b1, mb, mpar, mstop, mstart);
            begin wait_clks(20); axi_write(A_WDATA, 32'h0000_0007, 4'hF); end
        join
        check(mb == 8'h07 && mpar == 1'b1 && mstop == 1'b1, "0x07 has odd ones, so even parity bit = 1");
        wait_clks(400);

        // frame length and the gap between back-to-back frames
        //   no parity: start + 8 data = 9 bits low;  parity: 10 bits low;
        //   gap = 1 stop bit + 1 bit spent waiting in TX_SYNC = 2 bits
        $display("T6b frame length and inter-frame gap");
        for (k = 0; k < 2; k++) begin
            set_cfg(1, k[0]);
            fork
                mon_frame_timing(low_c, gap_c);
                begin
                    wait_clks(10);
                    axi_write(A_WDATA, 32'h0000_0000, 4'hF);
                    axi_write(A_WDATA, 32'h0000_0000, 4'hF);
                end
            join
            check(low_c == (k == 1 ? 10 : 9) * 32, "low time of a 0x00 frame (start + data [+ parity])");
            check(gap_c == 2 * 32, "gap between frames = stop bit + 1 bit");
            if (low_c != (k == 1 ? 10 : 9) * 32 || gap_c != 64)
                $display("   parity=%0d low=%0d clk gap=%0d clk", k, low_c, gap_c);
            wait_clks(1000);
        end

        // baud tick periods for the divisors used above
        $display("T6c tick periods and divisor change");
        set_cfg(1, 1'b0);
        measure_tick16_period(per);  check(per == 2,  "divisor 1: tick_16x every 2 clocks");
        measure_baud_period(per);    check(per == 32, "divisor 1: baud_tick every 32 clocks");
        set_cfg(3, 1'b0);
        measure_tick16_period(per);  check(per == 4,  "divisor 3: tick_16x every 4 clocks");
        measure_baud_period(per);    check(per == 64, "divisor 3: baud_tick every 64 clocks");

        // a smaller divisor must take effect at once, not after the old counter wraps
        set_cfg(200, 1'b0);
        wait_clks(300);                                    // counter is now well above 1
        set_cfg(1, 1'b0);
        fork
            begin @(negedge tx_o); t_start = $time; end
            begin axi_write(A_WDATA, 32'h0000_0000, 4'hF); t_push = $time; end
        join
        lat_c = int'((t_start - t_push) / 10);
        check(lat_c < 3 * 32, "TX starts within 3 bit times after lowering the divisor");
        if (lat_c >= 3 * 32) $display("   latency: %0d clocks", lat_c);
        wait_clks(600);

        // ---------------- T7 ----------------
        $display("T7 RX good frame / parity error / frame error / glitch");
        set_cfg(1, 1'b1);
        send_serial(8'h00, 1, 0, 0, 32, 2);
        send_serial(8'hFF, 1, 0, 0, 32, 2);
        send_serial(8'h5A, 1, 0, 0, 32, 2);
        wait_clks(64);
        read_byte_expect(8'h00, "T7 byte 0");
        read_byte_expect(8'hFF, "T7 byte 1");
        read_byte_expect(8'h5A, "T7 byte 2");
        expect_rx_empty("T7 after good frames");
        expect_err(3'b000, "T7 no error on good frames");

        send_serial(8'h33, 1, 1, 0, 32, 2);                // wrong parity
        wait_clks(64);
        expect_rx_empty("T7 bad-parity frame dropped");
        expect_err(3'b001, "T7 PARITY_ERR only");
        axi_write(A_ERR, 32'h7, 4'hF);
        expect_err(3'b000, "T7 W1C clears");

        send_serial(8'h44, 1, 0, 1, 32, 2);                // stop bit = 0
        wait_clks(64);
        expect_rx_empty("T7 bad-stop frame dropped");
        expect_err(3'b010, "T7 FRAME_ERR only");
        axi_write(A_ERR, 32'h7, 4'hF);

        send_serial(8'h81, 1, 0, 0, 32, 2);                // receiver recovered?
        wait_clks(64);
        read_byte_expect(8'h81, "T7 recovery frame");

        // glitch: low for 8 clocks (a quarter bit) must be ignored
        tb_rx = 1'b0; wait_clks(8); tb_rx = 1'b1;
        wait_clks(200);
        expect_rx_empty("T7 glitch ignored");
        expect_err(3'b000, "T7 glitch raised no flag");
        send_serial(8'hC3, 1, 0, 0, 32, 2);
        wait_clks(64);
        read_byte_expect(8'hC3, "T7 frame after glitch");

        // no parity mode
        set_cfg(1, 1'b0);
        send_serial(8'h96, 0, 0, 0, 32, 2);
        wait_clks(64);
        read_byte_expect(8'h96, "T7 no-parity frame");
        send_serial(8'h96, 0, 0, 1, 32, 2);
        wait_clks(64);
        expect_rx_empty("T7 no-parity bad stop dropped");
        expect_err(3'b010, "T7 no-parity FRAME_ERR");
        axi_write(A_ERR, 32'h7, 4'hF);

        // ---------------- T8 ----------------
        $display("T8 RX bit time +/-1.6 percent");
        set_cfg(3, 1'b1);                                  // nominal bit = 64 clocks
        for (k = 0; k < 4; k++) send_serial(pat(k + 300), 1, 0, 0, 65, 2);
        wait_clks(130);
        for (k = 0; k < 4; k++) read_byte_expect(pat(k + 300), "T8 slow source");
        for (k = 0; k < 4; k++) send_serial(pat(k + 400), 1, 0, 0, 63, 2);
        wait_clks(130);
        for (k = 0; k < 4; k++) read_byte_expect(pat(k + 400), "T8 fast source");
        expect_err(3'b000, "T8 no error flags");

        // ---------------- T9 ----------------
        $display("T9 back-to-back frames, overrun");
        set_cfg(1, 1'b0);
        for (k = 0; k < 10; k++) send_serial(pat(k + 500), 0, 0, 0, 32, 0);
        wait_clks(128);
        axi_read(A_STATUS, st);  check(st[3], "RX_FULL set");
        axi_read(A_LVL, r);      check(r[11:8] == 4'd8, "RX level is 8");
        expect_err(3'b100, "T9 OVERRUN_ERR set");
        for (k = 0; k < 8; k++) read_byte_expect(pat(k + 500), "T9 first 8 bytes survive");
        expect_rx_empty("T9 drained");
        axi_write(A_ERR, 32'h7, 4'hF);
        expect_err(3'b000, "T9 cleared");

        // parity-on back-to-back
        set_cfg(1, 1'b1);
        for (k = 0; k < 6; k++) send_serial(pat(k + 600), 1, 0, 0, 32, 0);
        wait_clks(128);
        for (k = 0; k < 6; k++) read_byte_expect(pat(k + 600), "T9 parity back-to-back");
        expect_err(3'b000, "T9 parity back-to-back: no flags");

        // ---------------- summary ----------------
        wait_clks(50);
        $fclose(arcf);
        if (errors == 0) begin
            $display("=== PASS : %0d checks ===", checks);
            $finish;
        end else begin
            $display("=== FAIL : %0d errors of %0d checks ===", errors, checks);
            $fatal(1, "tb_meds_s1_uart_top failed");
        end
    end

endmodule
