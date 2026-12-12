// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_dcache_store_miss_no_evict : a store miss while the set still has a free way
// Run through verif/unit/tb_s1_dcache_basic.sv:  make test-unit TB=s1_dcache_basic

module tb_dcache_store_miss_no_evict
  import s1_pkg::*;
(
  output logic        done,
  output int unsigned checks,
  output int unsigned errors
);

  `include "verif/unit/s1_dcache_basic/dcache_tb_common.svh"

  localparam logic [XLEN-1:0] DATA_1 = 64'h1122_3344_5566_7788;
  localparam logic [XLEN-1:0] DATA_2 = 64'hA1A2_A3A4_A5A6_A7A8;

  task automatic load_line(input string name, input int unsigned tag, input int unsigned set);
    for (int unsigned w = 0; w < WORDS; w++) begin
      load_check($sformatf("%s word %0d", name, w), addr_of(tag, set, w), HIT);
    end
  endtask

  initial begin
    done   = 1'b0;
    checks = 0;
    errors = 0;
    reset();

    // Write-allocate: the line is fetched and the store is merged into it.
    store_check("store miss A, byte 0", addr_of(1, 4, 3), 8'h01, DATA_1, MISS, NO_WB);
    load_line("A", 1, 4);
    store_check("store miss D, all bytes", addr_of(4, 6, 7), 8'hFF, DATA_2, MISS, NO_WB);
    load_line("D", 4, 6);
    store_check("store miss E, byte 7", addr_of(5, 11, 0), 8'h80, DATA_2, MISS, NO_WB);
    load_line("E", 5, 11);

    load_check("setup B", addr_of(2, 8, 0), MISS);
    store_check("store miss C", addr_of(3, 8, 2), 8'h0F, DATA_1, MISS, NO_WB);
    load_check("B survived", addr_of(2, 8, 0), HIT);
    load_check("C has its store", addr_of(3, 8, 2), HIT);

    // The line a store miss brought in is dirty, so it is written back when it leaves.
    load_check("miss F (evicts clean B)", addr_of(6, 8, 0), MISS, NO_WB);
    load_check("miss G (evicts dirty C)", addr_of(7, 8, 0), MISS, WB);
    wb_check("C written back", line_of(addr_of(3, 8, 2)));
    load_check("C comes back with its store", addr_of(3, 8, 2), MISS, NO_WB);

    finish_test();
  end

endmodule
