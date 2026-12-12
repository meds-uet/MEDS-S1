// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// tb_s1_csr_file : unit testbench for s1_csr_file (and s1_csr_legalize)
//
// Two instances are tested side by side, a machine-mode-only build and a
// machine-plus-user build, because several rules differ between them
// (mstatus.MPP, MPRV, which CSRs exist).  Expectations come from the generated
// table s1_csr_pkg::CSR_TABLE and the build parameters, never from literal
// values, so this testbench follows core_csr.yaml when it changes (R-V2).
//
//   1. legality   every one of the 4096 CSR addresses, from every privilege
//                 mode, read and write: legal exactly when the access matrix
//                 says so, and an illegal access reads zero
//   2. reset      every decoded CSR reads its reset value
//   3. writes     all-ones, all-zeros and random values to every decoded CSR:
//                 only the write-mask bits change, WARL fields stay legal,
//                 nothing else in the file moves
//   4. the three reads that are not storage: mhartid, misa, mip
//   5. counters   mcycle and minstret count, mcountinhibit stops them, and a
//                 software write to a counter wins over its increment
//   6. hardware writes beat a software write to the same CSR on the same edge
//   7. liveness   an illegal commit address never disturbs the file
//
// Run: make test-unit TB=s1_csr_file
// =============================================================================

module tb_s1_csr_file
  import s1_pkg::*;
  import s1_csr_pkg::*;
;

  localparam int unsigned N_DUT = 2;                 // 0: M only, 1: M + U
  localparam int unsigned N_HW  = 4;
  localparam int unsigned N_RANDOM_WRITES = 40;

  localparam logic [XLEN-1:0]   HART_ID  = XLEN'(5);
  localparam logic [MISA_W-1:0] MISA_EXT = MISA_I | MISA_A | MISA_C;

  // Field positions (privileged spec).
  localparam int unsigned MSTATUS_MPP  = 11;
  localparam int unsigned MSTATUS_MPRV = 17;
  localparam int unsigned IRQ_MSI      = 3;
  localparam int unsigned IRQ_MTI      = 7;
  localparam int unsigned IRQ_MEI      = 11;
  localparam int unsigned INHIBIT_CY   = 0;
  localparam int unsigned INHIBIT_IR   = 2;

  logic clk, rst_n;
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  // ---------------------------------------------------------------------------
  // The two devices under test share every stimulus.
  // ---------------------------------------------------------------------------
  logic [11:0]               addr;
  logic                      we;
  priv_lvl_e                 priv;
  csr_upd_t                  commit;
  logic [N_HW-1:0]           hw_we;
  logic [N_HW-1:0][11:0]     hw_addr;
  logic [N_HW-1:0][XLEN-1:0] hw_wdata;
  logic                      irq_ext, irq_timer, irq_soft, instret;

  logic [N_DUT-1:0][XLEN-1:0] rdata, mstatus, mie, mip, medeleg, mideleg, mepc, mtvec, sepc, stvec;
  logic [N_DUT-1:0]           illegal;
  logic [N_DUT-1:0][11:0]     ext_addr;
  logic [N_DUT-1:0][XLEN-1:0] ext_wdata;
  logic [N_DUT-1:0]           ext_we;

  for (genvar d = 0; d < N_DUT; d++) begin : g_dut
    s1_csr_file #(
      .U_MODE_PRESENT (d == 1),
      .S_MODE_PRESENT (1'b0),
      .PMP_REGIONS    (0),
      .HART_ID        (HART_ID),
      .MISA_EXT       (MISA_EXT | ((d == 1) ? MISA_U : '0)),
      .N_HW           (N_HW)
    ) dut (
      .clk_i           (clk),
      .rst_ni          (rst_n),
      .csr_addr_i      (addr),
      .csr_we_i        (we),
      .priv_i          (priv),
      .csr_rdata_o     (rdata[d]),
      .csr_illegal_o   (illegal[d]),
      .commit_i        (commit),
      .hw_we_i         (hw_we),
      .hw_addr_i       (hw_addr),
      .hw_wdata_i      (hw_wdata),
      .irq_m_ext_i     (irq_ext),
      .irq_m_timer_i   (irq_timer),
      .irq_m_soft_i    (irq_soft),
      .instret_i       (instret),
      .mstatus_o       (mstatus[d]),
      .mie_o           (mie[d]),
      .mip_o           (mip[d]),
      .medeleg_o       (medeleg[d]),
      .mideleg_o       (mideleg[d]),
      .mepc_o          (mepc[d]),
      .mtvec_o         (mtvec[d]),
      .sepc_o          (sepc[d]),
      .stvec_o         (stvec[d]),
      .ext_csr_addr_o  (ext_addr[d]),
      .ext_csr_wdata_o (ext_wdata[d]),
      .ext_csr_we_o    (ext_we[d]),
      .ext_csr_rdata_i ('0)
    );
  end

  // ---------------------------------------------------------------------------
  // Check helpers (R-V3)
  // ---------------------------------------------------------------------------
  int unsigned checks = 0;
  int unsigned errors = 0;

  task automatic check(input string name, input int unsigned d, input logic [11:0] a,
                       input logic [XLEN-1:0] got, input logic [XLEN-1:0] exp);
    checks++;
    if (got !== exp) begin
      errors++;
      if (errors <= 25) begin
        $display("  FAIL %-38s dut=%0d csr=0x%03h got=0x%016h exp=0x%016h", name, d, a, got, exp);
      end
    end
  endtask

  function automatic logic [XLEN-1:0] rand_word();
    logic [XLEN-1:0] w;
    for (int unsigned i = 0; i < XLEN; i += 32) w[i +: 32] = $urandom;
    return w;
  endfunction

  // ---------------------------------------------------------------------------
  // The reference: what the access matrix and the table say, written out
  // independently of the DUT's own lookups.
  // ---------------------------------------------------------------------------
  function automatic int entry_of(input logic [11:0] a);
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      if (CSR_TABLE[i].addr == a) return int'(i);
    end
    return -1;
  endfunction

  function automatic logic has_u(input int unsigned d);
    return (d == 1);
  endfunction

  // Does the CSR exist on this build?  S-mode and PMP are absent on both.
  function automatic logic exists(input int unsigned d, input logic [11:0] a);
    int e;
    e = entry_of(a);
    if (e < 0) return 1'b0;
    if (CSR_TABLE[e].gate_s || CSR_TABLE[e].gate_pmp) return 1'b0;
    if (CSR_TABLE[e].gate_u && !has_u(d)) return 1'b0;
    return !CSR_TABLE[e].debug_only;
  endfunction

  function automatic logic exp_legal(input int unsigned d, input logic [11:0] a,
                                     input priv_lvl_e p, input logic w);
    int e;
    e = entry_of(a);
    if (!exists(d, a)) return 1'b0;
    if (p < CSR_TABLE[e].min_priv) return 1'b0;
    return !(w && CSR_TABLE[e].read_only);
  endfunction

  function automatic logic [XLEN-1:0] exp_ro_const(input int unsigned d, input int e);
    return XLEN'(CSR_TABLE[e].ro_const | (has_u(d) ? CSR_TABLE[e].ro_const_if_u : 64'h0));
  endfunction

  // The value a write should leave in storage, from the old value.
  function automatic logic [XLEN-1:0] exp_write(input int unsigned d, input logic [11:0] a,
                                                input logic [XLEN-1:0] old,
                                                input logic [XLEN-1:0] wdata);
    int              e;
    logic [XLEN-1:0] mask, v;
    logic [1:0]      mpp;
    e    = entry_of(a);
    mask = XLEN'(CSR_TABLE[e].write_mask);
    v    = wdata & mask;
    if (a == CSR_MTVEC) begin
      // A reserved MODE keeps the MODE the register has.
      if (v[1]) v[1:0] = old[1:0];
    end
    if (a == CSR_MSTATUS) begin
      mpp = v[MSTATUS_MPP +: 2];
      if (!((mpp == PRIV_M) || (has_u(d) && (mpp == PRIV_U)))) begin
        v[MSTATUS_MPP +: 2] = has_u(d) ? PRIV_U : PRIV_M;
      end
      if (!has_u(d)) v[MSTATUS_MPRV] = 1'b0;
    end
    return (old & ~mask) | v;
  endfunction

  function automatic logic [XLEN-1:0] exp_reset(input int unsigned d, input logic [11:0] a);
    logic [XLEN-1:0] v;
    v = XLEN'(CSR_TABLE[entry_of(a)].reset_val);
    if ((a == CSR_MSTATUS) && !has_u(d)) v[MSTATUS_MPP +: 2] = PRIV_M;
    return v;
  endfunction

  // What a read returns for a stored value.
  function automatic logic [XLEN-1:0] exp_read(input int unsigned d, input logic [11:0] a,
                                               input logic [XLEN-1:0] stored);
    if (a == CSR_MHARTID) return HART_ID;
    if (a == CSR_MISA) begin
      return stored | exp_ro_const(d, entry_of(a)) | XLEN'(MISA_EXT | (has_u(d) ? MISA_U : '0));
    end
    return stored | exp_ro_const(d, entry_of(a));
  endfunction

  // mcycle and minstret move on their own; they are checked separately.
  function automatic logic free_running(input logic [11:0] a);
    return (a == CSR_MCYCLE) || (a == CSR_MINSTRET);
  endfunction

  // ---------------------------------------------------------------------------
  // Stimulus tasks.  Inputs change at a falling edge and outputs are read
  // just before the next one, so nothing races the DUT's clock edge.
  // ---------------------------------------------------------------------------
  task automatic idle();
    we       = 1'b0;
    commit   = '0;
    hw_we    = '0;
    hw_addr  = '0;
    hw_wdata = '0;
    instret  = 1'b0;
  endtask

  task automatic query(input logic [11:0] a, input priv_lvl_e p, input logic w);
    addr = a;
    priv = p;
    we   = w;
    #1;
  endtask

  // A software write as the pipeline does it: ask, then commit if legal.
  task automatic sw_write(input logic [11:0] a, input logic [XLEN-1:0] data);
    query(a, PRIV_M, 1'b1);
    commit.we    = 1'b1;
    commit.addr  = a;
    commit.wdata = data;
    @(negedge clk);
    idle();
  endtask

  logic [N_DUT-1:0][XLEN-1:0] model [4096];     // stored value of each decoded CSR

  task automatic check_all_stored(input string name);
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      logic [11:0] a;
      a = CSR_TABLE[i].addr;
      if (free_running(a)) continue;
      for (int unsigned d = 0; d < N_DUT; d++) begin
        if (!exists(d, a)) continue;
        query(a, PRIV_M, 1'b0);
        check(name, d, a, rdata[d], exp_read(d, a, model[a][d]));
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // Test sequence
  // ---------------------------------------------------------------------------
  logic [XLEN-1:0] c0, c1, patterns [3];
  int unsigned     n_legal, n_illegal;

  initial begin
    idle();
    addr = '0; priv = PRIV_M;
    irq_ext = 1'b0; irq_timer = 1'b0; irq_soft = 1'b0;
    n_legal = 0; n_illegal = 0;
    rst_n = 1'b0;
    repeat (3) @(negedge clk);
    rst_n = 1'b1;
    @(negedge clk);

    // -- 2. reset values (before anything is written) ---------------------------
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      for (int unsigned d = 0; d < N_DUT; d++) model[CSR_TABLE[i].addr][d] = exp_reset(d, CSR_TABLE[i].addr);
    end
    check_all_stored("reset value");

    // -- 1. legality of every address, mode and direction ------------------------
    for (int unsigned a = 0; a < 4096; a++) begin
      for (int unsigned m = 0; m < 2; m++) begin
        for (int unsigned w = 0; w < 2; w++) begin
          priv_lvl_e p;
          p = (m == 0) ? PRIV_M : PRIV_U;
          query(12'(a), p, w[0]);
          for (int unsigned d = 0; d < N_DUT; d++) begin
            logic ok;
            ok = exp_legal(d, 12'(a), p, w[0]);
            check("legality", d, 12'(a), XLEN'(illegal[d]), XLEN'(!ok));
            if (!ok) check("illegal access reads zero", d, 12'(a), rdata[d], '0);
            if (ok) n_legal++; else n_illegal++;
          end
        end
      end
    end

    // -- 3. writes: only the write-mask bits change, WARL stays legal -------------
    patterns[0] = '1;
    patterns[1] = '0;
    patterns[2] = {(XLEN/8){8'hA5}};
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      logic [11:0] a;
      a = CSR_TABLE[i].addr;
      if (free_running(a) || CSR_TABLE[i].read_only) continue;
      for (int unsigned k = 0; k < 3 + N_RANDOM_WRITES; k++) begin
        logic [XLEN-1:0] data;
        logic            any;
        data = (k < 3) ? patterns[k] : rand_word();
        any  = 1'b0;
        for (int unsigned d = 0; d < N_DUT; d++) begin
          if (exists(d, a)) begin
            model[a][d] = exp_write(d, a, model[a][d], data);
            any = 1'b1;
          end
        end
        if (!any) continue;
        // On a build where the CSR does not exist the query is illegal, and
        // the pipeline would not commit; both builds share `commit`, so the
        // commit is only driven when it is legal on at least one of them and
        // the other must then ignore it -- which is check 7.
        sw_write(a, data);
        for (int unsigned d = 0; d < N_DUT; d++) begin
          if (!exists(d, a)) continue;
          query(a, PRIV_M, 1'b0);
          check("write then read", d, a, rdata[d], exp_read(d, a, model[a][d]));
        end
      end
    end
    // After all of that, every CSR still holds exactly what the model says:
    // no write leaked into a neighbour.
    check_all_stored("no write leaked");

    // mstatus.MPP names a mode the build has, whatever was written.
    for (int unsigned v = 0; v < 4; v++) begin
      sw_write(CSR_MSTATUS, XLEN'(v) << MSTATUS_MPP);
      query(CSR_MSTATUS, PRIV_M, 1'b0);
      check("MPP is a mode the build has", 0, CSR_MSTATUS,
            XLEN'(rdata[0][MSTATUS_MPP +: 2]), XLEN'(PRIV_M));
      check("MPP is a mode the build has", 1, CSR_MSTATUS,
            XLEN'(rdata[1][MSTATUS_MPP +: 2]), XLEN'((v == 3) ? PRIV_M : PRIV_U));
    end
    sw_write(CSR_MSTATUS, XLEN'(1) << MSTATUS_MPRV);
    check("MPRV is zero without U-mode", 0, CSR_MSTATUS, XLEN'(mstatus[0][MSTATUS_MPRV]), '0);
    check("MPRV is writable with U-mode", 1, CSR_MSTATUS, XLEN'(mstatus[1][MSTATUS_MPRV]), XLEN'(1));

    // -- 4. mip follows the interrupt lines; software cannot set them ----------------
    for (int unsigned v = 0; v < 8; v++) begin
      logic [XLEN-1:0] lines;
      {irq_ext, irq_timer, irq_soft} = 3'(v);
      lines = (XLEN'(irq_ext) << IRQ_MEI) | (XLEN'(irq_timer) << IRQ_MTI)
            | (XLEN'(irq_soft) << IRQ_MSI);
      query(CSR_MIP, PRIV_M, 1'b0);
      for (int unsigned d = 0; d < N_DUT; d++) begin
        check("mip reads the lines", d, CSR_MIP, rdata[d], lines);
        check("mip tap", d, CSR_MIP, mip[d], lines);
      end
    end
    {irq_ext, irq_timer, irq_soft} = 3'b000;
    sw_write(CSR_MIP, '1);
    query(CSR_MIP, PRIV_M, 1'b0);
    for (int unsigned d = 0; d < N_DUT; d++) check("mip machine bits are read-only", d, CSR_MIP, rdata[d], '0);

    // -- 5. counters ----------------------------------------------------------------
    // The write sweep left a random value in mcountinhibit; start from "counting".
    sw_write(CSR_MCOUNTINHIBIT, '0);

    // mcycle counts every clock.
    query(CSR_MCYCLE, PRIV_M, 1'b0);  c0 = rdata[0];
    repeat (7) @(negedge clk);
    query(CSR_MCYCLE, PRIV_M, 1'b0);
    check("mcycle counts clocks", 0, CSR_MCYCLE, rdata[0], c0 + XLEN'(7));

    // minstret counts instret pulses, and only those.
    query(CSR_MINSTRET, PRIV_M, 1'b0);  c0 = rdata[0];
    repeat (4) @(negedge clk);
    query(CSR_MINSTRET, PRIV_M, 1'b0);
    check("minstret holds without a retirement", 0, CSR_MINSTRET, rdata[0], c0);
    instret = 1'b1;
    repeat (5) @(negedge clk);
    instret = 1'b0;
    query(CSR_MINSTRET, PRIV_M, 1'b0);
    check("minstret counts retirements", 0, CSR_MINSTRET, rdata[0], c0 + XLEN'(5));

    // A software write to a counter wins over that edge's increment.
    query(CSR_MINSTRET, PRIV_M, 1'b1);
    commit.we = 1'b1; commit.addr = CSR_MINSTRET; commit.wdata = XLEN'(1000); instret = 1'b1;
    @(negedge clk);
    idle();
    query(CSR_MINSTRET, PRIV_M, 1'b0);
    check("a write to minstret beats the increment", 0, CSR_MINSTRET, rdata[0], XLEN'(1000));
    sw_write(CSR_MCYCLE, XLEN'(5000));
    query(CSR_MCYCLE, PRIV_M, 1'b0);
    check("a write to mcycle beats the increment", 0, CSR_MCYCLE, rdata[0], XLEN'(5000));

    // mcountinhibit stops each counter independently.
    sw_write(CSR_MCOUNTINHIBIT, (XLEN'(1) << INHIBIT_CY) | (XLEN'(1) << INHIBIT_IR));
    query(CSR_MCYCLE, PRIV_M, 1'b0);    c0 = rdata[0];
    query(CSR_MINSTRET, PRIV_M, 1'b0);  c1 = rdata[0];
    instret = 1'b1;
    repeat (6) @(negedge clk);
    instret = 1'b0;
    query(CSR_MCYCLE, PRIV_M, 1'b0);
    check("mcountinhibit.CY stops mcycle", 0, CSR_MCYCLE, rdata[0], c0);
    query(CSR_MINSTRET, PRIV_M, 1'b0);
    check("mcountinhibit.IR stops minstret", 0, CSR_MINSTRET, rdata[0], c1);
    sw_write(CSR_MCOUNTINHIBIT, XLEN'(1) << INHIBIT_IR);
    repeat (3) @(negedge clk);
    query(CSR_MCYCLE, PRIV_M, 1'b0);
    check("clearing CY restarts mcycle", 0, CSR_MCYCLE, XLEN'(rdata[0] > c0), XLEN'(1));
    sw_write(CSR_MCOUNTINHIBIT, '0);

    // -- 6. a hardware write beats a software write on the same edge -------------------
    query(CSR_MEPC, PRIV_M, 1'b1);
    commit.we = 1'b1; commit.addr = CSR_MEPC; commit.wdata = XLEN'(64'h1111_1110);
    hw_we[0] = 1'b1; hw_addr[0] = CSR_MEPC;    hw_wdata[0] = XLEN'(64'h8000_0100);
    hw_we[1] = 1'b1; hw_addr[1] = CSR_MCAUSE;  hw_wdata[1] = {1'b1, {(XLEN-5){1'b0}}, 4'd7};
    hw_we[2] = 1'b1; hw_addr[2] = CSR_MTVAL;   hw_wdata[2] = XLEN'(64'hDEAD_BEEF);
    hw_we[3] = 1'b1; hw_addr[3] = CSR_MSTATUS; hw_wdata[3] = XLEN'(PRIV_M) << MSTATUS_MPP;
    @(negedge clk);
    idle();
    for (int unsigned d = 0; d < N_DUT; d++) begin
      query(CSR_MEPC, PRIV_M, 1'b0);
      check("trap entry beats a software write", d, CSR_MEPC, rdata[d], XLEN'(64'h8000_0100));
      query(CSR_MCAUSE, PRIV_M, 1'b0);
      check("four CSRs written on one edge", d, CSR_MCAUSE, rdata[d], {1'b1, {(XLEN-5){1'b0}}, 4'd7});
      query(CSR_MTVAL, PRIV_M, 1'b0);
      check("four CSRs written on one edge", d, CSR_MTVAL, rdata[d], XLEN'(64'hDEAD_BEEF));
      check("four CSRs written on one edge", d, CSR_MSTATUS,
            XLEN'(mstatus[d][MSTATUS_MPP +: 2]), XLEN'(PRIV_M));
    end

    // -- 7. liveness: a commit to an address that is not decoded changes nothing --------
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      for (int unsigned d = 0; d < N_DUT; d++) begin
        query(CSR_TABLE[i].addr, PRIV_M, 1'b0);
        model[CSR_TABLE[i].addr][d] = rdata[d];
      end
    end
    for (int unsigned k = 0; k < 64; k++) begin
      logic [11:0] a;
      a = 12'($urandom);
      if (entry_of(a) >= 0) continue;
      commit.we = 1'b1; commit.addr = a; commit.wdata = rand_word();
      @(negedge clk);
      idle();
    end
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      logic [11:0] a;
      a = CSR_TABLE[i].addr;
      if (free_running(a)) continue;
      for (int unsigned d = 0; d < N_DUT; d++) begin
        query(a, PRIV_M, 1'b0);
        check("an undecoded commit disturbs nothing", d, a, rdata[d], model[a][d]);
      end
    end

    // The sweep must have seen both kinds, or it tested nothing.
    check("legality sweep saw legal accesses",   0, '0, XLEN'(n_legal > 0),   XLEN'(1));
    check("legality sweep saw illegal accesses", 0, '0, XLEN'(n_illegal > 0), XLEN'(1));

    if (errors == 0) begin
      $display("=== PASS : %0d checks ===", checks);
      $finish;
    end else begin
      $display("=== FAIL : %0d errors of %0d checks ===", errors, checks);
      $fatal(1, "tb_s1_csr_file failed");
    end
  end

endmodule : tb_s1_csr_file
