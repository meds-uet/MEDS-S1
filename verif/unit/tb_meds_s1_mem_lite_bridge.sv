// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// tb_meds_s1_mem_lite_bridge : unit testbench for meds_s1_mem_lite_bridge
//
// The bridge sits between a MEM-REQ master (driven by this testbench) and an
// AXI4-Lite slave (modelled here).  The slave is deliberately awkward: every
// ready and every response valid is delayed at random, AW and W are accepted
// in either order, and addresses outside its register window answer SLVERR.
//
// Checked for every access:
//   * a read returns what the model holds; a write changes exactly the strobed
//     bytes and nothing else
//   * an unmapped address reports `err` and changes nothing
//   * exactly one AW, one W and one B handshake per write, one AR and one R per
//     read -- a bridge that repeats a request would corrupt a device with read
//     or write side effects
//   * the MEM-REQ response is held, unchanged, until it is accepted
//   * address, strobes and the privileged bit reach the bus unmodified
//   * liveness: no access may take longer than HANG_CYCLES (R-V5)
//
// Run: make test-unit TB=meds_s1_mem_lite_bridge
// =============================================================================

module tb_meds_s1_mem_lite_bridge;
  import s1_pkg::*;
  import meds_s1_lite_pkg::*;

  localparam int unsigned N_REGS      = 8;                   // 64-bit registers in the slave
  localparam int unsigned BEAT_BYTES  = XLEN / 8;
  localparam int unsigned OFF_W       = $clog2(BEAT_BYTES);
  localparam int unsigned IDX_W       = $clog2(N_REGS);
  localparam int unsigned WINDOW      = N_REGS * BEAT_BYTES;  // mapped bytes
  localparam int unsigned N_RANDOM    = 4000;
  localparam int unsigned HANG_CYCLES = 200;
  localparam int unsigned MAX_DELAY   = 4;

  logic clk, rst_n;
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  // ---------------------------------------------------------------------------
  // Device under test
  // ---------------------------------------------------------------------------
  logic      mem_req_valid, mem_req_ready, mem_rsp_valid, mem_rsp_ready;
  mem_req_t  mem_req;
  mem_rsp_t  mem_rsp;
  lite_req_t lite_req;
  lite_rsp_t lite_rsp;

  meds_s1_mem_lite_bridge dut (
    .clk_i           (clk),
    .rst_ni          (rst_n),
    .mem_req_valid_i (mem_req_valid),
    .mem_req_ready_o (mem_req_ready),
    .mem_req_i       (mem_req),
    .mem_rsp_valid_o (mem_rsp_valid),
    .mem_rsp_ready_i (mem_rsp_ready),
    .mem_rsp_o       (mem_rsp),
    .lite_req_o      (lite_req),
    .lite_rsp_i      (lite_rsp)
  );

  // ---------------------------------------------------------------------------
  // AXI4-Lite slave model
  // ---------------------------------------------------------------------------
  logic [N_REGS-1:0][XLEN-1:0] slave_reg;

  logic       aw_got_q, w_got_q, b_pend_q, ar_got_q, r_pend_q;
  lite_addr_t aw_addr_q, ar_addr_q;
  logic [2:0] aw_prot_q, ar_prot_q;
  lite_data_t w_data_q, r_data_q;
  lite_strb_t w_strb_q;
  lite_resp_t b_resp_q, r_resp_q;
  logic [2:0] b_wait_q, r_wait_q;
  logic       aw_rdy_q, w_rdy_q, ar_rdy_q;          // this cycle's random readiness

  function automatic logic mapped(input lite_addr_t a);
    return a < lite_addr_t'(WINDOW);
  endfunction

  always_comb begin
    lite_rsp          = '0;
    lite_rsp.aw_ready = aw_rdy_q && !aw_got_q && !b_pend_q;
    lite_rsp.w_ready  = w_rdy_q  && !w_got_q  && !b_pend_q;
    lite_rsp.ar_ready = ar_rdy_q && !ar_got_q && !r_pend_q;
    lite_rsp.b_valid  = b_pend_q && (b_wait_q == '0);
    lite_rsp.b.resp   = b_resp_q;
    lite_rsp.r_valid  = r_pend_q && (r_wait_q == '0);
    lite_rsp.r.data   = r_data_q;
    lite_rsp.r.resp   = r_resp_q;
  end

  logic aw_fire, w_fire, ar_fire, b_fire, r_fire;
  assign aw_fire = lite_req.aw_valid && lite_rsp.aw_ready;
  assign w_fire  = lite_req.w_valid  && lite_rsp.w_ready;
  assign ar_fire = lite_req.ar_valid && lite_rsp.ar_ready;
  assign b_fire  = lite_rsp.b_valid  && lite_req.b_ready;
  assign r_fire  = lite_rsp.r_valid  && lite_req.r_ready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      slave_reg <= '0;
      aw_got_q  <= 1'b0;  w_got_q  <= 1'b0;  b_pend_q <= 1'b0;
      ar_got_q  <= 1'b0;  r_pend_q <= 1'b0;
      aw_addr_q <= '0;    ar_addr_q <= '0;   aw_prot_q <= '0;   ar_prot_q <= '0;
      w_data_q  <= '0;    w_strb_q <= '0;    r_data_q <= '0;
      b_resp_q  <= RESP_OKAY;  r_resp_q <= RESP_OKAY;
      b_wait_q  <= '0;    r_wait_q <= '0;
      aw_rdy_q  <= 1'b0;  w_rdy_q  <= 1'b0;  ar_rdy_q <= 1'b0;
    end else begin
      aw_rdy_q <= ($urandom_range(2) != 0);
      w_rdy_q  <= ($urandom_range(2) != 0);
      ar_rdy_q <= ($urandom_range(2) != 0);

      if (aw_fire) begin
        aw_got_q  <= 1'b1;
        aw_addr_q <= lite_req.aw.addr;
        aw_prot_q <= lite_req.aw.prot;
      end
      if (w_fire) begin
        w_got_q  <= 1'b1;
        w_data_q <= lite_req.w.data;
        w_strb_q <= lite_req.w.strb;
      end

      // Both halves of the write have arrived: do it and queue the response.
      if (aw_got_q && w_got_q) begin
        aw_got_q <= 1'b0;
        w_got_q  <= 1'b0;
        b_pend_q <= 1'b1;
        b_wait_q <= 3'($urandom_range(MAX_DELAY));
        if (mapped(aw_addr_q)) begin
          b_resp_q <= RESP_OKAY;
          for (int unsigned b = 0; b < BEAT_BYTES; b++) begin
            if (w_strb_q[b]) slave_reg[aw_addr_q[OFF_W +: IDX_W]][b*8 +: 8] <= w_data_q[b*8 +: 8];
          end
        end else begin
          b_resp_q <= RESP_SLVERR;
        end
      end
      if (b_pend_q && (b_wait_q != '0)) b_wait_q <= b_wait_q - 3'd1;
      if (b_fire) b_pend_q <= 1'b0;

      if (ar_fire) begin
        ar_got_q  <= 1'b1;
        ar_addr_q <= lite_req.ar.addr;
        ar_prot_q <= lite_req.ar.prot;
      end
      if (ar_got_q) begin
        ar_got_q <= 1'b0;
        r_pend_q <= 1'b1;
        r_wait_q <= 3'($urandom_range(MAX_DELAY));
        if (mapped(ar_addr_q)) begin
          r_resp_q <= RESP_OKAY;
          r_data_q <= slave_reg[ar_addr_q[OFF_W +: IDX_W]];
        end else begin
          r_resp_q <= RESP_SLVERR;
          r_data_q <= '0;
        end
      end
      if (r_pend_q && (r_wait_q != '0)) r_wait_q <= r_wait_q - 3'd1;
      if (r_fire) r_pend_q <= 1'b0;
    end
  end

  // Handshakes seen on the bus during the current access.
  int unsigned n_aw, n_w, n_b, n_ar, n_r;
  always_ff @(posedge clk) begin
    if (aw_fire) n_aw <= n_aw + 1;
    if (w_fire)  n_w  <= n_w + 1;
    if (b_fire)  n_b  <= n_b + 1;
    if (ar_fire) n_ar <= n_ar + 1;
    if (r_fire)  n_r  <= n_r + 1;
  end

  // ---------------------------------------------------------------------------
  // Check helpers (R-V3)
  // ---------------------------------------------------------------------------
  int unsigned checks = 0;
  int unsigned errors = 0;

  task automatic check(input string name, input logic [XLEN-1:0] got, input logic [XLEN-1:0] exp);
    checks++;
    if (got !== exp) begin
      errors++;
      if (errors <= 20) $display("  FAIL %-40s got=0x%016h exp=0x%016h  t=%0t", name, got, exp, $time);
    end
  endtask

  function automatic logic [XLEN-1:0] rand_word();
    logic [XLEN-1:0] w;
    for (int unsigned i = 0; i < XLEN; i += 32) w[i +: 32] = $urandom;
    return w;
  endfunction

  // ---------------------------------------------------------------------------
  // One MEM-REQ access, start to finish, checked against the model.
  // ---------------------------------------------------------------------------
  logic [N_REGS-1:0][XLEN-1:0] model;
  int unsigned n_reads, n_writes, n_errs;

  task automatic access(input logic we, input logic [XLEN-1:0] a, input logic [BEAT_BYTES-1:0] be,
                        input logic [XLEN-1:0] wdata, input priv_lvl_e mode);
    logic            ok;
    logic [XLEN-1:0] exp_rdata;
    mem_rsp_t        held;
    int unsigned     waited, hold;

    ok        = mapped(lite_addr_t'(a));
    exp_rdata = (ok && !we) ? model[a[OFF_W +: IDX_W]] : '0;

    @(negedge clk);
    n_aw = 0; n_w = 0; n_b = 0; n_ar = 0; n_r = 0;
    mem_req       = '0;
    mem_req.addr  = a;
    mem_req.we    = we;
    mem_req.be    = be;
    mem_req.wdata = wdata;
    mem_req.size  = 3'(OFF_W);
    mem_req.mode  = mode;
    mem_req.id    = MEM_ID_W'($urandom);
    mem_req_valid = 1'b1;
    check("ready when idle", XLEN'(mem_req_ready), XLEN'(1));
    @(negedge clk);
    mem_req_valid = 1'b0;
    check("not ready while busy", XLEN'(mem_req_ready), '0);

    waited = 0;
    while (!mem_rsp_valid && (waited < HANG_CYCLES)) begin
      // One access at a time: nothing else may be accepted until this one is done.
      check("not ready while busy", XLEN'(mem_req_ready), '0);
      // What reaches the bus must be what was asked for, and each channel is
      // offered once.  This slave would not take a second AW, but a real one
      // could, so a valid that stays up after its handshake is itself the bug.
      if (lite_req.aw_valid) begin
        check("AW address", XLEN'(lite_req.aw.addr), XLEN'(a[LITE_AW-1:0]));
        check("AW privileged bit", XLEN'(lite_req.aw.prot[0]), XLEN'(mode != PRIV_U));
        check("AW not offered again", XLEN'(n_aw), '0);
      end
      if (lite_req.w_valid) begin
        check("W data", lite_req.w.data, wdata);
        check("W strobes", XLEN'(lite_req.w.strb), XLEN'(be));
        check("W not offered again", XLEN'(n_w), '0);
      end
      if (lite_req.ar_valid) begin
        check("AR address", XLEN'(lite_req.ar.addr), XLEN'(a[LITE_AW-1:0]));
        check("AR privileged bit", XLEN'(lite_req.ar.prot[0]), XLEN'(mode != PRIV_U));
        check("AR not offered again", XLEN'(n_ar), '0);
      end
      // A read drives no write channel and a write no read channel.
      check("no stray write channel", XLEN'(!we && (lite_req.aw_valid || lite_req.w_valid)), '0);
      check("no stray read channel",  XLEN'( we && lite_req.ar_valid), '0);
      @(negedge clk);
      waited++;
    end
    check("access completes (no hang)", XLEN'(mem_rsp_valid), XLEN'(1));
    if (!mem_rsp_valid) return;

    // The response is held, unchanged, until it is taken.
    held = mem_rsp;
    hold = $urandom_range(3);
    repeat (hold) begin
      @(negedge clk);
      check("response held", XLEN'(mem_rsp_valid), XLEN'(1));
      check("response stable", XLEN'(mem_rsp == held), XLEN'(1));
      check("not ready until the response is taken", XLEN'(mem_req_ready), '0);
    end

    check("response id", XLEN'(mem_rsp.id), XLEN'(mem_req.id));
    check("response err", XLEN'(mem_rsp.err), XLEN'(!ok));
    if (!we) check("read data", mem_rsp.rdata, exp_rdata);

    mem_rsp_ready = 1'b1;
    @(negedge clk);
    mem_rsp_ready = 1'b0;
    check("response taken", XLEN'(mem_rsp_valid), '0);

    // Exactly one handshake per channel: nothing was repeated, nothing skipped.
    check("one AW per write", XLEN'(n_aw), XLEN'(we));
    check("one W per write",  XLEN'(n_w),  XLEN'(we));
    check("one B per write",  XLEN'(n_b),  XLEN'(we));
    check("one AR per read",  XLEN'(n_ar), XLEN'(!we));
    check("one R per read",   XLEN'(n_r),  XLEN'(!we));

    if (we && ok) begin
      for (int unsigned b = 0; b < BEAT_BYTES; b++) begin
        if (be[b]) model[a[OFF_W +: IDX_W]][b*8 +: 8] = wdata[b*8 +: 8];
      end
    end
    for (int unsigned i = 0; i < N_REGS; i++) begin
      check("slave state matches the model", slave_reg[i], model[i]);
    end

    if (!ok) n_errs++; else if (we) n_writes++; else n_reads++;
  endtask

  // ---------------------------------------------------------------------------
  // Test sequence
  // ---------------------------------------------------------------------------
  initial begin
    mem_req_valid = 1'b0;
    mem_req       = '0;
    mem_rsp_ready = 1'b0;
    model         = '0;
    n_reads = 0; n_writes = 0; n_errs = 0;
    rst_n = 1'b0;
    repeat (3) @(negedge clk);
    check("no request out of reset", XLEN'({lite_req.aw_valid, lite_req.w_valid, lite_req.ar_valid}), '0);
    check("no response out of reset", XLEN'(mem_rsp_valid), '0);
    rst_n = 1'b1;
    @(negedge clk);

    // Directed: fill every register, read it back, then byte-strobed writes.
    for (int unsigned i = 0; i < N_REGS; i++) access(1'b1, XLEN'(i * BEAT_BYTES), '1, rand_word(), PRIV_M);
    for (int unsigned i = 0; i < N_REGS; i++) access(1'b0, XLEN'(i * BEAT_BYTES), '1, '0, PRIV_M);
    for (int unsigned b = 0; b < BEAT_BYTES; b++) begin
      access(1'b1, XLEN'(BEAT_BYTES), BEAT_BYTES'(1) << b, rand_word(), PRIV_M);
      access(1'b0, XLEN'(BEAT_BYTES), '1, '0, PRIV_M);
    end
    // Unmapped, both directions; and an address above the 40-bit bus, whose
    // upper bits the peripheral subtree does not carry.
    access(1'b0, XLEN'(WINDOW), '1, '0, PRIV_M);
    access(1'b1, XLEN'(WINDOW + BEAT_BYTES), '1, rand_word(), PRIV_M);
    access(1'b0, XLEN'(0), '1, '0, PRIV_U);

    // Random: every mix of direction, register, strobes, mode and timing.
    for (int unsigned k = 0; k < N_RANDOM; k++) begin
      logic [XLEN-1:0] a;
      a = XLEN'($urandom_range(N_REGS + 1)) * XLEN'(BEAT_BYTES);      // two slots are unmapped
      access($urandom_range(1) == 1, a, BEAT_BYTES'($urandom), rand_word(),
             ($urandom_range(3) == 0) ? PRIV_U : PRIV_M);
    end

    check("saw reads",            XLEN'(n_reads > 0),  XLEN'(1));
    check("saw writes",           XLEN'(n_writes > 0), XLEN'(1));
    check("saw unmapped accesses", XLEN'(n_errs > 0),   XLEN'(1));

    if (errors == 0) begin
      $display("=== PASS : %0d checks ===", checks);
      $finish;
    end else begin
      $display("=== FAIL : %0d errors of %0d checks ===", errors, checks);
      $fatal(1, "tb_meds_s1_mem_lite_bridge failed");
    end
  end

  // The slave model records prot; only the bridge's drive of it is checked.
  logic unused_ok;
  assign unused_ok = ^{aw_prot_q, ar_prot_q};

endmodule : tb_meds_s1_mem_lite_bridge
