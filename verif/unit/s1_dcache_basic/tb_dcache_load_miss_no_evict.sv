// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_dcache_load_miss_no_evict : a load miss while the set still has a free way
// Run through verif/unit/tb_s1_dcache_basic.sv:  make test-unit TB=s1_dcache_basic

module tb_dcache_load_miss_no_evict
  import s1_pkg::*;
(
  output logic        done,
  output int unsigned checks,
  output int unsigned errors
);

  `include "verif/unit/s1_dcache_basic/dcache_tb_common.svh"

  initial begin
    done   = 1'b0;
    checks = 0;
    errors = 0;
    reset();

    load_check("miss A (empty set)", addr_of(1, 5, 0), MISS);
    load_check("miss B (free way)", addr_of(2, 5, 0), MISS);
    load_check("A still cached", addr_of(1, 5, 0), HIT);
    load_check("B still cached", addr_of(2, 5, 0), HIT);

    load_check("miss on word 5", addr_of(1, 6, 5), MISS);
    load_check("word 0 came too", addr_of(1, 6, 0), HIT);
    load_check("word 7 came too", addr_of(1, 6, 7), HIT);

    for (int unsigned s = 7; s < 11; s++) begin
      load_check($sformatf("miss in set %0d", s), addr_of(1, s, 0), MISS);
    end

    finish_test();
  end

endmodule
