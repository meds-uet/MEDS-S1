// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_dcache_store_hit : a store to a line that is already in the cache
// Run through verif/unit/tb_s1_dcache_basic.sv:  make test-unit TB=s1_dcache_basic

module tb_dcache_store_hit
  import s1_pkg::*;
(
  output logic        done,
  output int unsigned checks,
  output int unsigned errors
);

  `include "verif/unit/s1_dcache_basic/dcache_tb_common.svh"

  localparam logic [XLEN-1:0] DATA_1 = 64'h1122_3344_5566_7788;
  localparam logic [XLEN-1:0] DATA_2 = 64'hA1A2_A3A4_A5A6_A7A8;
  localparam logic [XLEN-1:0] DATA_3 = 64'hC1C2_C3C4_C5C6_C7C8;

  task automatic load_line(input string name, input int unsigned tag, input int unsigned set);
    for (int unsigned w = 0; w < WORDS; w++) begin
      load_check($sformatf("%s word %0d", name, w), addr_of(tag, set, w), HIT);
    end
  endtask

  // A load right behind a store hit. The single-port data SRAM cannot write the store and read
  // the load in one cycle, so this catches a cache that tries.
  task automatic store_then_load_check(input string name, input logic [XLEN-1:0] st_addr,
                                       input logic [XLEN-1:0] wdata,
                                       input logic [XLEN-1:0] ld_addr);
    int unsigned rsps;
    logic        take_req;
    shadow[word_of(st_addr)] = wdata;
    @(negedge clk);
    lsu_req       = '0;
    lsu_req.addr  = st_addr;
    lsu_req.we    = 1'b1;
    lsu_req.be    = 8'hFF;
    lsu_req.wdata = wdata;
    lsu_req.size  = 3'd3;
    lsu_req.mode  = PRIV_M;
    lsu_req_valid = 1'b1;
    lsu_rsp_ready = 1'b1;
    rsps          = 0;
    while (rsps < 2) begin
      #1;
      take_req = lsu_req_valid && lsu_req_ready;
      if (lsu_rsp_valid) begin
        if (rsps == 1) check({name, ": load data"}, lsu_rsp.rdata, expected(ld_addr));
        rsps++;
      end
      @(negedge clk);
      if (take_req && lsu_req.we) begin
        lsu_req.we   = 1'b0;
        lsu_req.addr = ld_addr;
      end else if (take_req) begin
        lsu_req_valid = 1'b0;
      end
    end
  endtask

  initial begin
    done   = 1'b0;
    checks = 0;
    errors = 0;
    reset();

    load_check("setup A", addr_of(1, 3, 0), MISS);
    store_check("store A word 2, all bytes", addr_of(1, 3, 2), 8'hFF, DATA_1, HIT);
    load_line("A after word 2", 1, 3);

    store_check("store A word 4, byte 0", addr_of(1, 3, 4), 8'h01, DATA_2, HIT);
    load_check("A word 4 after byte 0", addr_of(1, 3, 4), HIT);
    store_check("store A word 4, byte 7", addr_of(1, 3, 4), 8'h80, DATA_2, HIT);
    load_check("A word 4 after byte 7", addr_of(1, 3, 4), HIT);
    store_check("store A word 4, bytes 2-5", addr_of(1, 3, 4), 8'h3C, DATA_3, HIT);
    load_check("A word 4 after bytes 2-5", addr_of(1, 3, 4), HIT);

    store_check("store A word 0", addr_of(1, 3, 0), 8'hFF, DATA_3, HIT);
    store_check("store A word 7", addr_of(1, 3, 7), 8'hFF, DATA_2, HIT);
    load_line("A after words 0 and 7", 1, 3);

    store_check("store A word 5, low half", addr_of(1, 3, 5), 8'h0F, DATA_1, HIT);
    store_check("store A word 5, high half", addr_of(1, 3, 5), 8'hF0, DATA_2, HIT);
    load_check("A word 5 has both halves", addr_of(1, 3, 5), HIT);

    store_then_load_check("store then load, same word", addr_of(1, 3, 6), DATA_1,
                          addr_of(1, 3, 6));
    store_then_load_check("store then load, other word", addr_of(1, 3, 1), DATA_2,
                          addr_of(1, 3, 2));
    load_line("A after store then load", 1, 3);

    // A store to one way must not touch the other way.
    load_check("setup A", addr_of(1, 7, 0), MISS);
    load_check("setup B", addr_of(2, 7, 0), MISS);
    store_check("store B (way 1)", addr_of(2, 7, 1), 8'hFF, DATA_1, HIT);
    load_check("B has the new word", addr_of(2, 7, 1), HIT);
    load_check("A is unchanged", addr_of(1, 7, 1), HIT);
    store_check("store A (way 0)", addr_of(1, 7, 1), 8'hFF, DATA_2, HIT);
    load_check("A has the new word", addr_of(1, 7, 1), HIT);
    load_check("B is unchanged", addr_of(2, 7, 1), HIT);

    // A store hit makes its line the most recently used, and dirty.
    load_check("setup A", addr_of(1, 9, 0), MISS);
    load_check("setup B", addr_of(2, 9, 0), MISS);
    store_check("store A", addr_of(1, 9, 0), 8'hFF, DATA_3, HIT);
    load_check("miss C (must evict clean B)", addr_of(3, 9, 0), MISS, NO_WB);
    load_check("C is cached", addr_of(3, 9, 0), HIT);
    load_check("B evicts dirty A", addr_of(2, 9, 0), MISS, WB);
    wb_check("A written back", line_of(addr_of(1, 9, 0)));
    load_check("A comes back with its store", addr_of(1, 9, 0), MISS, NO_WB);

    finish_test();
  end

endmodule
