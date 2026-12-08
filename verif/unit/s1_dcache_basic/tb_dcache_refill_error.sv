// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_dcache_refill_error : a refill that memory answers with an error
// Run through verif/unit/tb_s1_dcache_basic.sv:  make test-unit TB=s1_dcache_basic

module tb_dcache_refill_error
  import s1_pkg::*;
(
  output logic        done,
  output int unsigned checks,
  output int unsigned errors
);

  `include "verif/unit/s1_dcache_basic/dcache_tb_common.svh"

  localparam logic [XLEN-1:0] DATA_1 = 64'h1122_3344_5566_7788;

  task automatic error_check(input string name, input logic we, input logic [XLEN-1:0] a);
    logic [XLEN-1:0] d;
    logic            e, ok;
    int unsigned     r0, lat;
    r0 = refills;
    access(we, a, 8'hFF, 64'hDEAD_BEEF_DEAD_BEEF, d, e, lat, ok);
    check({name, ": err"},       XLEN'(e),            XLEN'(1));
    check({name, ": errcode"},   XLEN'(last_errcode), XLEN'(2'b01));
    check({name, ": handshake"}, XLEN'(ok),           XLEN'(1));
    check({name, ": refills"},   XLEN'(refills - r0), XLEN'(1));
  endtask

  initial begin
    done   = 1'b0;
    checks = 0;
    errors = 0;
    reset();

    // The failed refill wrote over A's way, so A must be gone and B kept.
    load_check("setup A", addr_of(1, 21, 0), MISS);
    load_check("setup B", addr_of(2, 21, 0), MISS);
    err_lines[line_of(addr_of(3, 21, 0))] = 1'b1;
    error_check("load C, bad line", 1'b0, addr_of(3, 21, 2));
    error_check("load C again, not kept", 1'b0, addr_of(3, 21, 2));
    load_check("B survived", addr_of(2, 21, 0), HIT);
    load_check("A is gone", addr_of(1, 21, 0), MISS);

    err_lines[line_of(addr_of(4, 22, 0))] = 1'b1;
    error_check("store to a bad line", 1'b1, addr_of(4, 22, 5));
    err_lines.delete(line_of(addr_of(4, 22, 0)));
    load_check("the failed store changed nothing", addr_of(4, 22, 5), MISS);

    // A dirty victim is still written back before the bad refill.
    load_check("setup A", addr_of(1, 23, 0), MISS);
    store_check("store A", addr_of(1, 23, 1), 8'hFF, DATA_1, HIT);
    load_check("setup B", addr_of(2, 23, 0), MISS);
    err_lines[line_of(addr_of(3, 23, 0))] = 1'b1;
    error_check("load C, bad line, dirty victim", 1'b0, addr_of(3, 23, 0));
    wb_check("A written back", line_of(addr_of(1, 23, 0)));
    load_check("A comes back with its store", addr_of(1, 23, 1), MISS);

    // The bad line leaves its way empty while LRU points at A, so the next miss must fill the
    // empty way and keep A.
    load_check("setup A", addr_of(1, 24, 0), MISS);
    load_check("setup B", addr_of(2, 24, 0), MISS);
    load_check("touch A", addr_of(1, 24, 0), HIT);
    err_lines[line_of(addr_of(3, 24, 0))] = 1'b1;
    error_check("load C, bad line (evicts B)", 1'b0, addr_of(3, 24, 0));
    load_check("miss D (takes the empty way)", addr_of(4, 24, 0), MISS);
    load_check("A survived", addr_of(1, 24, 0), HIT);
    load_check("D is cached", addr_of(4, 24, 0), HIT);

    finish_test();
  end

endmodule
