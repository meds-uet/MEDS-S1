// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_dcache_load_hit : a load of a line that is already in the cache
// Run through verif/unit/tb_s1_dcache_basic.sv:  make test-unit TB=s1_dcache_basic

module tb_dcache_load_hit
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

    load_check("setup A", addr_of(1, 5, 0), MISS);
    load_check("hit A", addr_of(1, 5, 0), HIT);
    for (int unsigned w = 1; w < WORDS; w++) begin
      load_check($sformatf("hit A word %0d", w), addr_of(1, 5, w), HIT);
    end
    repeat (4) load_check("hit A repeated", addr_of(1, 5, 3), HIT);

    load_check("setup B", addr_of(2, 5, 0), MISS);
    load_check("hit B", addr_of(2, 5, 0), HIT);
    load_check("hit A after B", addr_of(1, 5, 0), HIT);

    hit_stream_check("back-to-back hits A", addr_of(1, 5, 0), WORDS);
    hit_stream_check("back-to-back hits B", addr_of(2, 5, 0), WORDS);
    hit_stream_check("back-to-back hits, stalled", addr_of(1, 5, 0), WORDS, 1'b1);

    finish_test();
  end

endmodule
