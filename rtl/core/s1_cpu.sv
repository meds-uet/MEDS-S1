// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// s1_cpu : the complete S1 CPU -- pipeline plus privileged state     [COMPLETE]
//
// This is the module an SoC instantiates.  It is two blocks and their wiring:
//
//   s1_core   the five-stage pipeline (IF, ID, EX, MEM, WB)
//   s1_csr    the CSR file, the trap unit and the interrupt picker
//
// s1_core keeps everything privileged behind ports so that the pipeline can be
// read and tested on its own; this module closes those ports.  What it leaves
// open is what belongs to the system, not to the CPU:
//
//   imem / dmem   memory, over I2 MEM-REQ
//   chk / pma     the physical-memory attributes of the address being accessed,
//                 which come from the SoC's memory map
//   irq_*         the three machine interrupt lines
//   rvfi          the retirement trace
//
// What this build does not have, and how that is made safe rather than silent:
//
//   RV64M         no multiplier/divider is attached: RV64M_EN = 0 makes the
//                 encodings illegal instead of stalling EX for ever.
//   Zicbom/Zicboz nothing executes cache-block operations: ZICBO_EN = 0 makes
//                 them illegal instead of retiring CBO.ZERO as a no-op.
//   PMP           no PMP unit: every access is permitted (zero PMP entries).
//   MXIF          no coprocessor: the port is tied off, x_issue_valid stays 0.
//   U-mode        off by default.  The RTL carries it behind U_MODE_PRESENT but
//                 only the machine-mode build is verified by ACT4.
//
// Reference: SPEC Part II; INTERFACES.md I2, I6, I7.
// Contract: docs/modules/s1_cpu.md.  Verified by: verif/ACT4 (make act4).
// =============================================================================

module s1_cpu
  import s1_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC       = BOOT_ADDR,
  parameter logic [XLEN-1:0] HART_ID        = '0,
  parameter bit              U_MODE_PRESENT = 1'b0
) (
  input  logic            clk_i,
  input  logic            rst_ni,

  // ---- Instruction memory, MEM-REQ (INTERFACES.md I2) ----------------------
  output logic            imem_req_valid_o,
  input  logic            imem_req_ready_i,
  output mem_req_t        imem_req_o,
  input  logic            imem_rsp_valid_i,
  output logic            imem_rsp_ready_o,
  input  mem_rsp_t        imem_rsp_i,

  // ---- Data memory, MEM-REQ --------------------------------------------------
  output logic            dmem_req_valid_o,
  input  logic            dmem_req_ready_i,
  output mem_req_t        dmem_req_o,
  input  logic            dmem_rsp_valid_i,
  output logic            dmem_rsp_ready_o,
  input  mem_rsp_t        dmem_rsp_i,

  // ---- Physical-memory attributes of the data access in MEM (SPEC 11) -------
  // One query per access, answered combinationally in the same cycle.
  output logic [XLEN-1:0] chk_addr_o,
  output logic [2:0]      chk_size_o,       // log2 bytes
  output logic            chk_rd_o,
  output logic            chk_wr_o,
  output priv_lvl_e       chk_priv_o,
  input  pma_t            pma_i,
  input  logic            pma_fault_i,      // unmapped, or width not allowed

  // ---- Machine interrupt lines, level-sensitive (INTERFACES.md I7) ----------
  input  logic            irq_m_ext_i,      // PLIC
  input  logic            irq_m_timer_i,    // CLINT mtip
  input  logic            irq_m_soft_i,     // CLINT msip

  // ---- Status ------------------------------------------------------------------
  output logic            fence_i_o,        // FENCE.I retired: flush an I-cache
  output logic            store_err_o,      // bus error draining a committed store
  output logic [XLEN-1:0] store_err_addr_o,

  // ---- RVFI trace (INTERFACES.md I6) -------------------------------------------
  output rvfi_t           rvfi_o
);

  // What this build executes.  misa follows from these, so the two cannot drift.
  localparam bit RV64M_EN = 1'b0;
  localparam bit ZICBO_EN = 1'b0;

  localparam logic [MISA_W-1:0] MISA_EXT = MISA_I | MISA_A | MISA_C
                                         | (RV64M_EN       ? MISA_M : '0)
                                         | (U_MODE_PRESENT ? MISA_U : '0);

  // ---- s1_core <-> s1_csr ------------------------------------------------------
  logic [11:0]     csr_addr;
  logic            csr_re, csr_we, csr_illegal;
  logic [XLEN-1:0] csr_rdata;
  csr_upd_t        csr_commit;
  trap_req_t       trap_req;
  logic            mret;
  logic [XLEN-1:0] trap_vec, mepc;
  priv_lvl_e       priv, priv_data;
  logic            irq_valid;
  logic [5:0]      irq_code;
  logic            instret;

  // ---- unattached units ----------------------------------------------------------
  logic            md_start, md_flush, chk_ex;
  muldiv_op_e      md_op;
  logic [XLEN-1:0] md_a, md_b;

  logic            perf_br_taken, perf_br_mispredict, perf_load_retired, perf_store_retired;
  logic            perf_sb_full, perf_muldiv_stall, perf_load_use, perf_hazard_stall;

  logic            x_issue_valid, x_commit_valid, x_commit_kill, x_result_ready;
  logic [31:0]     x_issue_instr;
  logic [1:0]      x_issue_mode;
  logic [3:0]      x_issue_id, x_commit_id;
  logic [63:0]     x_issue_pc;
  logic [2:0][63:0] x_issue_rs;
  logic [2:0]      x_issue_rs_valid;

  s1_core #(
    .RESET_PC (RESET_PC),
    .MXIF_EN  (1'b0),
    .RV64M_EN (RV64M_EN),
    .ZICBO_EN (ZICBO_EN)
  ) u_core (
    .clk_i                (clk_i),
    .rst_ni               (rst_ni),

    .imem_req_valid_o     (imem_req_valid_o),
    .imem_req_ready_i     (imem_req_ready_i),
    .imem_req_o           (imem_req_o),
    .imem_rsp_valid_i     (imem_rsp_valid_i),
    .imem_rsp_ready_o     (imem_rsp_ready_o),
    .imem_rsp_i           (imem_rsp_i),

    .dmem_req_valid_o     (dmem_req_valid_o),
    .dmem_req_ready_i     (dmem_req_ready_i),
    .dmem_req_o           (dmem_req_o),
    .dmem_rsp_valid_i     (dmem_rsp_valid_i),
    .dmem_rsp_ready_o     (dmem_rsp_ready_o),
    .dmem_rsp_i           (dmem_rsp_i),

    .fence_i_o            (fence_i_o),
    .store_err_o          (store_err_o),
    .store_err_addr_o     (store_err_addr_o),

    .chk_addr_o           (chk_addr_o),
    .chk_size_o           (chk_size_o),
    .chk_rd_o             (chk_rd_o),
    .chk_wr_o             (chk_wr_o),
    .chk_ex_o             (chk_ex),
    .chk_priv_o           (chk_priv_o),
    .pma_i                (pma_i),
    .pma_fault_i          (pma_fault_i),
    .pmp_allow_i          (1'b1),           // zero PMP entries: nothing is denied

    // No multiplier/divider.  RV64M_EN = 0 means EX never starts one, so the
    // answer below is never used; `done` is held high so that if it ever were,
    // the pipeline would not hang.
    .md_start_o           (md_start),
    .md_op_o              (md_op),
    .md_a_o               (md_a),
    .md_b_o               (md_b),
    .md_flush_o           (md_flush),
    .md_done_i            (1'b1),
    .md_result_i          ('0),

    .csr_addr_o           (csr_addr),
    .csr_re_o             (csr_re),
    .csr_we_o             (csr_we),
    .csr_rdata_i          (csr_rdata),
    .csr_illegal_i        (csr_illegal),
    .csr_commit_o         (csr_commit),
    .trap_req_o           (trap_req),
    .mret_o               (mret),
    .trap_vec_i           (trap_vec),
    .mepc_i               (mepc),
    .priv_i               (priv),
    .priv_data_i          (priv_data),
    .irq_valid_i          (irq_valid),
    .irq_code_i           (irq_code),
    .instret_o            (instret),

    // The event lines feed mhpmcounter3-31, which read zero until the event
    // counters are built (SPEC 12).
    .perf_br_taken_o      (perf_br_taken),
    .perf_br_mispredict_o (perf_br_mispredict),
    .perf_load_retired_o  (perf_load_retired),
    .perf_store_retired_o (perf_store_retired),
    .perf_sb_full_o       (perf_sb_full),
    .perf_muldiv_stall_o  (perf_muldiv_stall),
    .perf_load_use_o      (perf_load_use),
    .perf_hazard_stall_o  (perf_hazard_stall),

    // MXIF-1.0: no coprocessor attached (INTERFACES.md I1).
    .x_issue_valid_o      (x_issue_valid),
    .x_issue_ready_i      (1'b0),
    .x_issue_instr_o      (x_issue_instr),
    .x_issue_mode_o       (x_issue_mode),
    .x_issue_id_o         (x_issue_id),
    .x_issue_pc_o         (x_issue_pc),
    .x_issue_rs_o         (x_issue_rs),
    .x_issue_rs_valid_o   (x_issue_rs_valid),
    .x_issue_accept_i     (1'b0),
    .x_issue_writeback_i  (1'b0),
    .x_issue_dualwrite_i  (1'b0),
    .x_issue_loadstore_i  (1'b0),
    .x_commit_valid_o     (x_commit_valid),
    .x_commit_id_o        (x_commit_id),
    .x_commit_kill_o      (x_commit_kill),
    .x_norollback_i       (1'b0),
    .x_norollback_id_i    ('0),
    .x_result_valid_i     (1'b0),
    .x_result_ready_o     (x_result_ready),
    .x_result_id_i        ('0),
    .x_result_rd_i        ('0),
    .x_result_data_i      ('0),
    .x_result_we_i        (1'b0),
    .x_result_exc_i       (1'b0),
    .x_result_exccode_i   ('0),
    .x_idle_i             (1'b1),

    .rvfi_o               (rvfi_o)
  );

  s1_csr #(
    .U_MODE_PRESENT (U_MODE_PRESENT),
    .S_MODE_PRESENT (1'b0),
    .HART_ID        (HART_ID),
    .MISA_EXT       (MISA_EXT)
  ) u_csr (
    .clk_i         (clk_i),
    .rst_ni        (rst_ni),

    .csr_addr_i    (csr_addr),
    .csr_re_i      (csr_re),
    .csr_we_i      (csr_we),
    .csr_rdata_o   (csr_rdata),
    .csr_illegal_o (csr_illegal),

    .csr_commit_i  (csr_commit),

    .trap_req_i    (trap_req),
    .mret_i        (mret),
    .trap_vec_o    (trap_vec),
    .mepc_o        (mepc),

    .priv_o        (priv),
    .priv_data_o   (priv_data),

    .irq_valid_o   (irq_valid),
    .irq_code_o    (irq_code),

    .instret_i     (instret),

    .irq_m_ext_i   (irq_m_ext_i),
    .irq_m_timer_i (irq_m_timer_i),
    .irq_m_soft_i  (irq_m_soft_i)
  );

  logic unused_ok;
  assign unused_ok = ^{md_start, md_op, md_a, md_b, md_flush, chk_ex,
                       perf_br_taken, perf_br_mispredict, perf_load_retired,
                       perf_store_retired, perf_sb_full, perf_muldiv_stall,
                       perf_load_use, perf_hazard_stall,
                       x_issue_valid, x_issue_instr, x_issue_mode, x_issue_id,
                       x_issue_pc, x_issue_rs, x_issue_rs_valid,
                       x_commit_valid, x_commit_id, x_commit_kill, x_result_ready};

endmodule : s1_cpu
