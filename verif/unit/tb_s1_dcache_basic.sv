// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_s1_dcache_basic : tests of s1_dcache_basic, in verif/unit/s1_dcache_basic/  [WIP -- R-03]
// Each test has its own cache, so one failing test cannot hide behind another.
// Run:  make test-unit TB=s1_dcache_basic

`include "verif/unit/s1_dcache_basic/tb_dcache_load_hit.sv"
`include "verif/unit/s1_dcache_basic/tb_dcache_load_miss_no_evict.sv"
`include "verif/unit/s1_dcache_basic/tb_dcache_load_miss_evict.sv"
`include "verif/unit/s1_dcache_basic/tb_dcache_store_hit.sv"
`include "verif/unit/s1_dcache_basic/tb_dcache_store_miss_no_evict.sv"
`include "verif/unit/s1_dcache_basic/tb_dcache_store_miss_evict.sv"
`include "verif/unit/s1_dcache_basic/tb_dcache_refill_error.sv"

module tb_s1_dcache_basic;

  localparam int unsigned N = 7;

  logic        done   [N];
  int unsigned checks [N];
  int unsigned errors [N];

  tb_dcache_load_hit            u_ld_hit   (.done(done[0]), .checks(checks[0]), .errors(errors[0]));
  tb_dcache_load_miss_no_evict  u_ld_miss  (.done(done[1]), .checks(checks[1]), .errors(errors[1]));
  tb_dcache_load_miss_evict     u_ld_evict (.done(done[2]), .checks(checks[2]), .errors(errors[2]));
  tb_dcache_store_hit           u_st_hit   (.done(done[3]), .checks(checks[3]), .errors(errors[3]));
  tb_dcache_store_miss_no_evict u_st_miss  (.done(done[4]), .checks(checks[4]), .errors(errors[4]));
  tb_dcache_store_miss_evict    u_st_evict (.done(done[5]), .checks(checks[5]), .errors(errors[5]));
  tb_dcache_refill_error        u_ref_err  (.done(done[6]), .checks(checks[6]), .errors(errors[6]));

  localparam string NAMES [N] = '{"load hit", "load miss, no eviction", "load miss, eviction",
                                  "store hit", "store miss, no eviction", "store miss, eviction",
                                  "refill error"};

  initial begin
    int unsigned total_checks, total_errors;
    bit          all_done;
    do begin
      #10;
      all_done = 1'b1;
      for (int i = 0; i < N; i++) all_done &= done[i];
    end while (!all_done);

    total_checks = 0;
    total_errors = 0;
    for (int i = 0; i < N; i++) begin
      $display("  %-30s %s  (%0d checks, %0d errors)", NAMES[i], (errors[i] == 0) ? "PASS" : "FAIL",
               checks[i], errors[i]);
      total_checks += checks[i];
      total_errors += errors[i];
    end
    if (total_errors == 0) begin
      $display("=== PASS : %0d checks ===", total_checks);
      $finish;
    end else begin
      $display("=== FAIL : %0d errors of %0d checks ===", total_errors, total_checks);
      $fatal(1, "tb_s1_dcache_basic failed");
    end
  end

  // A cache that never answers must fail, not hang.
  initial begin
    #1000000;
    $display("=== FAIL : timeout, a test did not finish ===");
    $fatal(1, "tb_s1_dcache_basic timeout");
  end

endmodule
