// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// tb_meds_s1_act : the ACT4 test harness                          [TESTBENCH]
//
// The smallest system that can run an architectural certification test:
//
//                    +---------+  imem (I2)   +-------------------------+
//                    |         |<------------>|  RAM model, 8 MiB        |
//                    |  s1_cpu |  dmem (I2)   |  0x8000_0000             |
//                    |         |<----+------->|  (also watches `tohost`) |
//                    +---------+     |        +-------------------------+
//                      ^  ^  ^       |        +-------------------------+
//             MEI ---- |  |  |       +------->|  meds_s1_mem_lite_bridge |
//         (test dev)   |  |  |       |        |    -> meds_s1_clint      |
//             MTI -----+  |  |       |        |  0x0200_0000             |
//             MSI --------+  |       |        +-------------------------+
//            (CLINT)         |       |        +-------------------------+
//                            |       +------->|  test device             |
//                            +----------------|  0x0300_0000             |
//                                             +-------------------------+
//
// Everything in the left column and the CLINT path is real RTL from rtl/.  The
// RAM, the test device and the tohost watcher are models, and exist only here.
//
// The memory map below must match verif/ACT4/config/meds-s1-rv64-m/
// (link.ld, sail.json, rvmodel_macros.h).
//
// Run by scripts/run_act4.py.  Plusargs:
//   +hex=<file>        the test image, $readmemh format (scripts/elf2hex.py)
//   +tohost=<hex>      address of the `tohost` symbol in that image
//   +max_cycles=<n>    give up after n clocks (default 2,000,000)
//   +stall             withhold ready and delay responses at random, to
//                      exercise the pipeline's hazards
//   +trace=<file>      write one line per retired instruction
//   +pipe=<file>       write one line per clock: which instruction is in which
//                      pipeline register (scripts/gen_pipeline_charts.py draws the
//                      pipeline charts in docs/ from these)
//
// A test ends by storing to `tohost`: 1 is a pass, anything else a fail.
// =============================================================================

module tb_meds_s1_act;
  import s1_pkg::*;
  import meds_s1_lite_pkg::*;

  // ---------------------------------------------------------------------------
  // Memory map
  // ---------------------------------------------------------------------------
  localparam logic [XLEN-1:0] RAM_BASE    = 64'h0000_0000_8000_0000;
  localparam logic [XLEN-1:0] RAM_BYTES   = 64'h0000_0000_0080_0000;   // 8 MiB
  localparam logic [XLEN-1:0] CLINT_BASE  = 64'h0000_0000_0200_0000;
  localparam logic [XLEN-1:0] CLINT_BYTES = 64'h0000_0000_0001_0000;   // 64 KiB
  localparam logic [XLEN-1:0] SIG_BASE    = 64'h0000_0000_0300_0000;
  localparam logic [XLEN-1:0] SIG_BYTES   = 64'h0000_0000_0000_1000;   // 4 KiB

  localparam int unsigned BEAT_BYTES = XLEN / 8;
  localparam int unsigned OFF_W      = $clog2(BEAT_BYTES);
  localparam int unsigned RAM_WORDS  = int'(RAM_BYTES) / BEAT_BYTES;
  localparam int unsigned RAM_IDX_W  = $clog2(RAM_WORDS);

  // The test device: the reference model's "simple interrupt generator".
  localparam logic [XLEN-1:0] SIG_VERSION_OFFSET  = 64'h0;
  localparam logic [XLEN-1:0] SIG_PLATFORM_OFFSET = 64'h4;
  localparam logic [31:0]     SIG_VERSION         = 32'h0001_0001;     // 1.1
  localparam int unsigned     SIG_MSI_BIT         = 3;
  localparam int unsigned     SIG_MEI_BIT         = 11;
  localparam int unsigned     SIG_SET_BIT         = 31;

  // HTIF: device 1, command 1 in tohost[63:48] is "print the low byte".
  localparam logic [15:0] HTIF_PUTCHAR = 16'h0101;

  function automatic logic in_region(input logic [XLEN-1:0] addr,
                                     input logic [XLEN-1:0] base,
                                     input logic [XLEN-1:0] bytes);
    return (addr >= base) && (addr < base + bytes);
  endfunction

  // ---------------------------------------------------------------------------
  // Clock, reset, run control
  // ---------------------------------------------------------------------------
  logic clk, rst_n;

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  string           hex_file, trace_file, pipe_file;
  logic [XLEN-1:0] tohost_addr;
  longint unsigned max_cycles;
  logic            stall_en;
  int              trace_fd, pipe_fd;

  logic [XLEN-1:0] ram [RAM_WORDS];

  initial begin
    if (!$value$plusargs("hex=%s", hex_file)) begin
      $fatal(1, "tb_meds_s1_act: +hex=<file> is required");
    end
    if (!$value$plusargs("tohost=%h", tohost_addr)) begin
      $fatal(1, "tb_meds_s1_act: +tohost=<hex address> is required");
    end
    if (!$value$plusargs("max_cycles=%d", max_cycles)) max_cycles = 64'd2_000_000;
    stall_en = $test$plusargs("stall") != 0;
    trace_fd = 0;
    if ($value$plusargs("trace=%s", trace_file)) trace_fd = $fopen(trace_file, "w");
    pipe_fd = 0;
    if ($value$plusargs("pipe=%s", pipe_file)) pipe_fd = $fopen(pipe_file, "w");

    for (int unsigned i = 0; i < RAM_WORDS; i++) ram[i] = '0;
    $readmemh(hex_file, ram);

    rst_n = 1'b0;
    repeat (5) @(negedge clk);
    rst_n = 1'b1;
  end

  // ---------------------------------------------------------------------------
  // Device under test
  // ---------------------------------------------------------------------------
  logic      imem_req_valid, imem_req_ready, imem_rsp_valid, imem_rsp_ready;
  mem_req_t  imem_req;
  mem_rsp_t  imem_rsp;
  logic      dmem_req_valid, dmem_req_ready, dmem_rsp_valid, dmem_rsp_ready;
  mem_req_t  dmem_req;
  mem_rsp_t  dmem_rsp;

  logic [XLEN-1:0] chk_addr;
  logic [2:0]      chk_size;
  logic            chk_rd, chk_wr;
  priv_lvl_e       chk_priv;
  pma_t            pma;
  logic            pma_fault;

  logic            irq_m_ext, irq_m_timer, irq_m_soft;
  logic            fence_i, store_err;
  logic [XLEN-1:0] store_err_addr;
  rvfi_t           rvfi;

  s1_cpu #(
    .RESET_PC (RAM_BASE)
  ) u_cpu (
    .clk_i            (clk),
    .rst_ni           (rst_n),
    .imem_req_valid_o (imem_req_valid),
    .imem_req_ready_i (imem_req_ready),
    .imem_req_o       (imem_req),
    .imem_rsp_valid_i (imem_rsp_valid),
    .imem_rsp_ready_o (imem_rsp_ready),
    .imem_rsp_i       (imem_rsp),
    .dmem_req_valid_o (dmem_req_valid),
    .dmem_req_ready_i (dmem_req_ready),
    .dmem_req_o       (dmem_req),
    .dmem_rsp_valid_i (dmem_rsp_valid),
    .dmem_rsp_ready_o (dmem_rsp_ready),
    .dmem_rsp_i       (dmem_rsp),
    .chk_addr_o       (chk_addr),
    .chk_size_o       (chk_size),
    .chk_rd_o         (chk_rd),
    .chk_wr_o         (chk_wr),
    .chk_priv_o       (chk_priv),
    .pma_i            (pma),
    .pma_fault_i      (pma_fault),
    .irq_m_ext_i      (irq_m_ext),
    .irq_m_timer_i    (irq_m_timer),
    .irq_m_soft_i     (irq_m_soft),
    .fence_i_o        (fence_i),
    .store_err_o      (store_err),
    .store_err_addr_o (store_err_addr),
    .rvfi_o           (rvfi)
  );

  // ---------------------------------------------------------------------------
  // Physical memory attributes.  In the full SoC this decode is generated from
  // the memory map (SPEC 11); here it is the three regions above.  An access
  // that is not wholly inside one region, or whose width a device does not
  // accept, is a fault.
  // ---------------------------------------------------------------------------
  logic [XLEN-1:0] chk_last;
  assign chk_last = chk_addr + ((XLEN'(1) << chk_size) - XLEN'(1));

  always_comb begin
    pma       = '0;
    pma_fault = 1'b1;
    if (in_region(chk_addr, RAM_BASE, RAM_BYTES) && in_region(chk_last, RAM_BASE, RAM_BYTES)) begin
      pma.cacheable     = 1'b1;
      pma.idempotent    = 1'b1;
      pma.strong_order  = 1'b0;
      pma.atomic_lrsc   = 1'b1;
      pma.atomic_amo    = 1'b1;
      pma.align_natural = 1'b0;
      pma_fault         = 1'b0;
    end else if (in_region(chk_addr, CLINT_BASE, CLINT_BYTES)
                 && in_region(chk_last, CLINT_BASE, CLINT_BYTES)) begin
      pma.strong_order  = 1'b1;
      pma.align_natural = 1'b1;
      pma_fault         = !(chk_size inside {3'd2, 3'd3});      // 4 or 8 bytes
    end else if (in_region(chk_addr, SIG_BASE, SIG_BYTES)
                 && in_region(chk_last, SIG_BASE, SIG_BYTES)) begin
      pma.strong_order  = 1'b1;
      pma.align_natural = 1'b1;
      pma_fault         = (chk_size != 3'd2);                   // 4 bytes only
    end
  end

  // ---------------------------------------------------------------------------
  // Random back-pressure (+stall).  Registered, so a port's ready never
  // changes within a cycle.
  // ---------------------------------------------------------------------------
  logic i_hold_q, d_hold_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      i_hold_q <= 1'b0;
      d_hold_q <= 1'b0;
    end else begin
      i_hold_q <= stall_en && ($urandom_range(3) == 0);
      d_hold_q <= stall_en && ($urandom_range(3) == 0);
    end
  end

  function automatic logic [2:0] rsp_delay();
    return stall_en ? 3'($urandom_range(3)) : 3'd0;
  endfunction

  // ---------------------------------------------------------------------------
  // Instruction port: RAM only.  A fetch from anywhere else is a bus error,
  // which the core reports as an instruction access fault.
  // ---------------------------------------------------------------------------
  logic       i_pend_q;
  logic [2:0] i_wait_q;
  mem_rsp_t   i_rsp_q;
  logic       i_fire, i_rsp_fire;

  assign imem_rsp_valid = i_pend_q && (i_wait_q == '0);
  assign imem_rsp       = i_rsp_q;
  assign i_rsp_fire     = imem_rsp_valid && imem_rsp_ready;
  assign imem_req_ready = !i_hold_q && (!i_pend_q || i_rsp_fire);
  assign i_fire         = imem_req_valid && imem_req_ready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      i_pend_q <= 1'b0;
      i_wait_q <= '0;
      i_rsp_q  <= '0;
    end else begin
      if (i_pend_q && (i_wait_q != '0)) i_wait_q <= i_wait_q - 3'd1;
      if (i_rsp_fire)                   i_pend_q <= 1'b0;
      if (i_fire) begin
        i_pend_q   <= 1'b1;
        i_wait_q   <= rsp_delay();
        i_rsp_q    <= '0;
        i_rsp_q.id <= imem_req.id;
        if (in_region(imem_req.addr, RAM_BASE, RAM_BYTES)) begin
          i_rsp_q.rdata <= ram[RAM_IDX_W'((imem_req.addr - RAM_BASE) >> OFF_W)];
        end else begin
          i_rsp_q.err <= 1'b1;
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Data port: RAM, CLINT (through the bridge) or the test device.
  // ---------------------------------------------------------------------------
  logic d_sel_ram, d_sel_clint, d_sel_sig;
  assign d_sel_ram   = in_region(dmem_req.addr, RAM_BASE,   RAM_BYTES);
  assign d_sel_clint = in_region(dmem_req.addr, CLINT_BASE, CLINT_BYTES);
  assign d_sel_sig   = in_region(dmem_req.addr, SIG_BASE,   SIG_BYTES);

  // -- CLINT, behind the I2 -> AXI4-Lite bridge --------------------------------
  logic      br_req_valid, br_req_ready, br_rsp_valid;
  mem_rsp_t  br_rsp;
  lite_req_t lite_req;
  lite_rsp_t lite_rsp;
  logic      clint_msip;

  assign br_req_valid = dmem_req_valid && d_sel_clint && !d_hold_q;

  meds_s1_mem_lite_bridge u_bridge (
    .clk_i           (clk),
    .rst_ni          (rst_n),
    .mem_req_valid_i (br_req_valid),
    .mem_req_ready_o (br_req_ready),
    .mem_req_i       (dmem_req),
    .mem_rsp_valid_o (br_rsp_valid),
    .mem_rsp_ready_i (dmem_rsp_ready),
    .mem_rsp_o       (br_rsp),
    .lite_req_o      (lite_req),
    .lite_rsp_i      (lite_rsp)
  );

  meds_s1_clint u_clint (
    .clk_i      (clk),
    .rst_ni     (rst_n),
    .rtc_tick_i (1'b1),                 // mtime advances once per clock here
    .lite_req_i (lite_req),
    .lite_rsp_o (lite_rsp),
    .msip_o     (clint_msip),
    .mtip_o     (irq_m_timer)
  );

  // -- RAM and the test device, answered locally --------------------------------
  logic       d_pend_q;
  logic [2:0] d_wait_q;
  mem_rsp_t   d_rsp_q;
  logic       d_local_valid, d_local_fire, d_fire_local;
  logic       sig_mei_q, sig_msi_q;

  assign d_local_valid = d_pend_q && (d_wait_q == '0);
  assign d_local_fire  = d_local_valid && dmem_rsp_ready;

  assign dmem_req_ready = !d_hold_q
                       && (d_sel_clint ? br_req_ready : (!d_pend_q || d_local_fire));
  assign d_fire_local   = dmem_req_valid && dmem_req_ready && !d_sel_clint;

  // One request is outstanding at a time, so at most one of these is valid.
  assign dmem_rsp_valid = br_rsp_valid || d_local_valid;
  assign dmem_rsp       = br_rsp_valid ? br_rsp : d_rsp_q;

  assign irq_m_ext  = sig_mei_q;
  assign irq_m_soft = clint_msip || sig_msi_q;

  logic [RAM_IDX_W-1:0] d_idx;
  logic [XLEN-1:0]      d_old, d_new, d_bit_mask;
  logic [31:0]          sig_wdata;
  logic [XLEN-1:0]      sig_offset;
  logic                 tohost_hit;

  assign d_idx      = RAM_IDX_W'((dmem_req.addr - RAM_BASE) >> OFF_W);
  assign d_old      = ram[d_idx];
  assign tohost_hit = d_sel_ram && (d_idx == RAM_IDX_W'((tohost_addr - RAM_BASE) >> OFF_W));

  always_comb begin
    for (int unsigned b = 0; b < BEAT_BYTES; b++) begin
      d_bit_mask[b*8 +: 8] = {8{dmem_req.be[b]}};
    end
  end
  assign d_new = (d_old & ~d_bit_mask) | (dmem_req.wdata & d_bit_mask);

  // I2 puts byte A on lane A mod 8, so a 4-byte access at offset 4 uses the
  // upper half of the beat.
  assign sig_offset = (dmem_req.addr - SIG_BASE) & ~XLEN'(3);
  assign sig_wdata  = 32'(dmem_req.wdata >> (32'(dmem_req.addr[OFF_W-1:0]) * 8));

  logic       halted_q, passed_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      d_pend_q  <= 1'b0;
      d_wait_q  <= '0;
      d_rsp_q   <= '0;
      sig_mei_q <= 1'b0;
      sig_msi_q <= 1'b0;
      halted_q  <= 1'b0;
      passed_q  <= 1'b0;
    end else begin
      if (d_pend_q && (d_wait_q != '0)) d_wait_q <= d_wait_q - 3'd1;
      if (d_local_fire)                 d_pend_q <= 1'b0;

      if (d_fire_local) begin
        d_pend_q   <= 1'b1;
        d_wait_q   <= rsp_delay();
        d_rsp_q    <= '0;
        d_rsp_q.id <= dmem_req.id;

        if (d_sel_ram) begin
          if (dmem_req.we) begin
            ram[d_idx] <= d_new;
            if (tohost_hit) begin
              if (d_new[63:48] == HTIF_PUTCHAR) begin
                $write("%c", d_new[7:0]);
                ram[d_idx] <= '0;                 // the host consumes the command
              end else if (d_new != '0) begin
                halted_q <= 1'b1;
                passed_q <= (d_new == XLEN'(1));
              end
            end
          end else begin
            d_rsp_q.rdata <= d_old;
          end
        end else if (d_sel_sig) begin
          if (dmem_req.we && (sig_offset == SIG_PLATFORM_OFFSET)) begin
            if (sig_wdata[SIG_MEI_BIT]) sig_mei_q <= sig_wdata[SIG_SET_BIT];
            if (sig_wdata[SIG_MSI_BIT]) sig_msi_q <= sig_wdata[SIG_SET_BIT];
          end else if (!dmem_req.we && (sig_offset == SIG_VERSION_OFFSET)) begin
            d_rsp_q.rdata <= XLEN'(SIG_VERSION) << (32'(dmem_req.addr[OFF_W-1:0]) * 8);
          end
        end else begin
          d_rsp_q.err <= 1'b1;                    // nothing is mapped here
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // End of test, timeout, trace
  // ---------------------------------------------------------------------------
  longint unsigned cycles_q, retired_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cycles_q  <= '0;
      retired_q <= '0;
    end else begin
      cycles_q <= cycles_q + 64'd1;
      if (rvfi.valid && !rvfi.trap) retired_q <= retired_q + 64'd1;

      if ((trace_fd != 0) && rvfi.valid) begin
        $fwrite(trace_fd, "%0d pc=%016h insn=%08h%s", rvfi.order, rvfi.pc_rdata, rvfi.insn,
                rvfi.trap ? " TRAP" : "");
        if (rvfi.rd_addr != '0) $fwrite(trace_fd, " x%0d=%016h", rvfi.rd_addr, rvfi.rd_wdata);
        if (rvfi.mem.rmask != '0)
          $fwrite(trace_fd, " rd[%016h]=%016h", rvfi.mem.addr, rvfi.mem.rdata);
        if (rvfi.mem.wmask != '0)
          $fwrite(trace_fd, " wr[%016h]=%016h", rvfi.mem.addr, rvfi.mem.wdata);
        $fwrite(trace_fd, " next=%016h\n", rvfi.pc_wdata);
      end

      if (halted_q) begin
        if (trace_fd != 0) $fclose(trace_fd);
        if (pipe_fd != 0)  $fclose(pipe_fd);
        $display("");
        $display("tb_meds_s1_act: %0d cycles, %0d instructions retired", cycles_q, retired_q);
        if (passed_q) begin
          $display("=== PASS ===");
          $finish;
        end else begin
          $display("=== FAIL : the test reported a failure through tohost ===");
          $fatal(1, "tb_meds_s1_act: test failed");
        end
      end else if (cycles_q >= max_cycles) begin
        if (trace_fd != 0) $fclose(trace_fd);
        $display("");
        $display("=== FAIL : no result after %0d cycles (last retired pc %016h) ===",
                 cycles_q, rvfi.pc_rdata);
        $fatal(1, "tb_meds_s1_act: timeout");
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Pipeline occupancy trace (+pipe).  Every instruction gets a serial number
  // when it is loaded into IF/ID, and the number follows it from register to
  // register, so a chart can tell two executions of the same pc apart and can
  // show an instruction that was squashed.  This reads the pipeline's own
  // handshakes; it drives nothing.
  //
  //   one line per clock:   <cycle> F|D|X|M|W fields, then event flags
  //     F  the instruction being loaded into IF/ID this cycle (leaving fetch)
  //     D  in the IF/ID register      X  in ID/EX
  //     M  in EX/MEM                  W  in MEM/WB;  `c` = it commits this cycle
  //     !redirect  EX redirects fetch       !flush  WB flushes the pipeline
  //     !trap !irq !mret  what WB is doing  !dmem-rd !dmem-wr  a request accepted on dmem
  // ---------------------------------------------------------------------------
  int unsigned p_next_id, p_d_id, p_x_id, p_m_id, p_w_id;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      p_next_id <= 1;
      p_d_id    <= 0;
      p_x_id    <= 0;
      p_m_id    <= 0;
      p_w_id    <= 0;
    end else begin
      if (u_cpu.u_core.u_fetch.load) begin
        p_d_id    <= p_next_id;
        p_next_id <= p_next_id + 1;
      end
      if (u_cpu.u_core.u_id.advance)  p_x_id <= p_d_id;
      if (u_cpu.u_core.u_ex.fire)     p_m_id <= p_x_id;
      if (u_cpu.u_core.u_mem.accept)  p_w_id <= p_m_id;

      if (pipe_fd != 0) begin
        $fwrite(pipe_fd, "%0d", cycles_q);
        if (u_cpu.u_core.u_fetch.load)
          $fwrite(pipe_fd, " F %0d %h", p_next_id, u_cpu.u_core.u_fetch.ins.pc);
        if (u_cpu.u_core.fetch_rsp_valid)
          $fwrite(pipe_fd, " D %0d %h", p_d_id, u_cpu.u_core.fetch_rsp.pc);
        if (u_cpu.u_core.id_ex_valid)
          $fwrite(pipe_fd, " X %0d %h", p_x_id, u_cpu.u_core.id_ex.op.pc);
        if (u_cpu.u_core.ex_mem_valid)
          $fwrite(pipe_fd, " M %0d %h", p_m_id, u_cpu.u_core.ex_mem.pc);
        if (u_cpu.u_core.u_mem.mw_valid_q)
          $fwrite(pipe_fd, " W %0d %h", p_w_id, u_cpu.u_core.mem_wb.pc);
        if (rvfi.valid && !rvfi.trap)       $fwrite(pipe_fd, " c");
        if (u_cpu.u_core.ex_redirect_valid) $fwrite(pipe_fd, " !redirect");
        if (u_cpu.u_core.wb_flush)          $fwrite(pipe_fd, " !flush");
        if (u_cpu.u_core.trap_req_o.valid && u_cpu.u_core.trap_req_o.is_irq)
          $fwrite(pipe_fd, " !irq");
        if (u_cpu.u_core.trap_req_o.valid && !u_cpu.u_core.trap_req_o.is_irq)
          $fwrite(pipe_fd, " !trap");
        if (u_cpu.u_core.mret_o)            $fwrite(pipe_fd, " !mret");
        if (dmem_req_valid && dmem_req_ready && dmem_req.we)  $fwrite(pipe_fd, " !dmem-wr");
        if (dmem_req_valid && dmem_req_ready && !dmem_req.we) $fwrite(pipe_fd, " !dmem-rd");
        $fwrite(pipe_fd, "\n");
      end
    end
  end

  // Signals the harness has no use for: nothing here is a cache or an
  // imprecise-fault handler, and the PMA decode does not depend on the access
  // direction or privilege.
  logic unused_ok;
  assign unused_ok = ^{fence_i, store_err, store_err_addr, chk_rd, chk_wr, chk_priv,
                       imem_req.we, imem_req.be, imem_req.wdata, imem_req.size, imem_req.mode,
                       dmem_req.size, dmem_req.mode};

endmodule
