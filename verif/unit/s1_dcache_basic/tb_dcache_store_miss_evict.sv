// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_dcache_store_miss_evict : a store miss while both ways of the set are full
// Run through verif/unit/tb_s1_dcache_basic.sv:  make test-unit TB=s1_dcache_basic

module tb_dcache_store_miss_evict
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

  initial begin
    done   = 1'b0;
    checks = 0;
    errors = 0;
    reset();

    load_check("setup A", addr_of(1, 10, 0), MISS);
    load_check("setup B", addr_of(2, 10, 0), MISS);
    store_check("store miss C (evicts clean A)", addr_of(3, 10, 1), 8'hFF, DATA_1, MISS, NO_WB);
    load_check("B survived", addr_of(2, 10, 0), HIT);
    load_check("C has its store", addr_of(3, 10, 1), HIT);
    load_check("A was evicted (evicts clean B)", addr_of(1, 10, 0), MISS, NO_WB);

    load_check("setup A", addr_of(1, 12, 0), MISS);
    store_check("store A", addr_of(1, 12, 5), 8'h3C, DATA_2, HIT);
    load_check("setup B", addr_of(2, 12, 0), MISS);
    store_check("store miss C (evicts dirty A)", addr_of(3, 12, 6), 8'hF0, DATA_3, MISS, WB);
    wb_check("A written back", line_of(addr_of(1, 12, 0)));
    load_check("C has its store", addr_of(3, 12, 6), HIT);
    load_check("B survived", addr_of(2, 12, 0), HIT);
    load_check("A comes back with its store", addr_of(1, 12, 5), MISS, WB);
    wb_check("C written back", line_of(addr_of(3, 12, 0)));

    // A refilled line is clean, so it leaves without a write-back.
    load_check("miss D (evicts clean B)", addr_of(4, 12, 0), MISS, NO_WB);
    load_check("miss E (evicts clean A)", addr_of(5, 12, 0), MISS, NO_WB);

    load_check("setup A", addr_of(1, 14, 0), MISS);
    store_check("store A", addr_of(1, 14, 7), 8'hFF, DATA_1, HIT);
    load_check("setup B", addr_of(2, 14, 0), MISS);
    load_check("load miss C (evicts dirty A)", addr_of(3, 14, 0), MISS, WB);
    wb_check("A written back", line_of(addr_of(1, 14, 0)));
    load_check("A comes back with its store", addr_of(1, 14, 7), MISS, NO_WB);

    finish_test();
  end

endmodule
