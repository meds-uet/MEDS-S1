// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// s1_csr : the CSR and trap subsystem                                [COMPLETE]
//
// Everything privileged that the pipeline keeps outside itself, behind the
// ports s1_core already declares:
//
//   s1_csr_file    the CSRs: storage, access checks, counters
//   s1_trap_unit   trap entry, MRET, the current privilege mode
//   s1_irq_prio    which pending interrupt is taken
//
// This module only wires the three together.  It has no logic of its own
// beyond selecting the effective privilege for data accesses (MPRV).
//
//   s1_core port                         this module
//   ----------------------------------   ------------------------------------
//   csr_addr_o, csr_re_o, csr_we_o   ->  query: value and legality, same cycle
//   csr_rdata_i, csr_illegal_i       <-
//   csr_commit_o                     ->  the write, at retire
//   trap_req_o, mret_o               ->  trap entry / return
//   trap_vec_i, mepc_i               <-  where the pipeline goes next
//   priv_i, priv_data_i              <-  current mode; mode for loads/stores
//   irq_valid_i, irq_code_i          <-  an interrupt to take, already chosen
//   instret_o                        ->  minstret
//
// Reference: SPEC section 10; INTERFACES.md I7.
// Contract: docs/modules/s1_csr.md.  Testbench: verif/unit/tb_s1_csr.sv.
// =============================================================================

module s1_csr
  import s1_pkg::*;
#(
  parameter bit                U_MODE_PRESENT = 1'b0,
  parameter bit                S_MODE_PRESENT = 1'b0,
  parameter logic [XLEN-1:0]   HART_ID        = '0,
  parameter logic [MISA_W-1:0] MISA_EXT       = MISA_I
) (
  input  logic            clk_i,
  input  logic            rst_ni,

  // ---- Query from EX: side-effect free, answered in the same cycle --------
  input  logic [11:0]     csr_addr_i,
  input  logic            csr_re_i,
  input  logic            csr_we_i,
  output logic [XLEN-1:0] csr_rdata_o,
  output logic            csr_illegal_o,

  // ---- The only write, from WB ---------------------------------------------
  input  csr_upd_t        csr_commit_i,

  // ---- Traps and MRET, from WB ----------------------------------------------
  input  trap_req_t       trap_req_i,
  input  logic            mret_i,
  output logic [XLEN-1:0] trap_vec_o,     // valid in the cycle trap_req_i.valid is
  output logic [XLEN-1:0] mepc_o,

  // ---- Privilege -------------------------------------------------------------
  output priv_lvl_e       priv_o,         // current mode
  output priv_lvl_e       priv_data_o,    // mode for loads and stores (after MPRV)

  // ---- The interrupt to take, if any -----------------------------------------
  output logic            irq_valid_o,
  output logic [5:0]      irq_code_o,

  // ---- Counters ----------------------------------------------------------------
  input  logic            instret_i,

  // ---- Machine interrupt lines, level-sensitive (INTERFACES.md I7) ----------
  input  logic            irq_m_ext_i,    // from the PLIC
  input  logic            irq_m_timer_i,  // from the CLINT
  input  logic            irq_m_soft_i    // from the CLINT
);

  localparam int unsigned N_HW = 4;

  // mstatus field positions (privileged spec).
  localparam int unsigned MSTATUS_SIE  = 1;
  localparam int unsigned MSTATUS_MIE  = 3;
  localparam int unsigned MSTATUS_MPP  = 11;   // [12:11]
  localparam int unsigned MSTATUS_MPRV = 17;

  logic [XLEN-1:0] mstatus, mie, mip, medeleg, mideleg, mepc, mtvec, sepc, stvec;

  logic [N_HW-1:0]           hw_we;
  logic [N_HW-1:0][11:0]     hw_addr;
  logic [N_HW-1:0][XLEN-1:0] hw_wdata;

  priv_lvl_e       priv;
  logic            redirect_valid;
  logic [XLEN-1:0] redirect_pc;
  logic [XLEN-1:0] ext_csr_wdata;
  logic [11:0]     ext_csr_addr;
  logic            ext_csr_we;

  s1_csr_file #(
    .U_MODE_PRESENT (U_MODE_PRESENT),
    .S_MODE_PRESENT (S_MODE_PRESENT),
    .PMP_REGIONS    (0),
    .HART_ID        (HART_ID),
    .MISA_EXT       (MISA_EXT),
    .N_HW           (N_HW)
  ) u_csr_file (
    .clk_i           (clk_i),
    .rst_ni          (rst_ni),

    .csr_addr_i      (csr_addr_i),
    .csr_we_i        (csr_we_i),
    .priv_i          (priv),
    .csr_rdata_o     (csr_rdata_o),
    .csr_illegal_o   (csr_illegal_o),

    .commit_i        (csr_commit_i),

    .hw_we_i         (hw_we),
    .hw_addr_i       (hw_addr),
    .hw_wdata_i      (hw_wdata),

    .irq_m_ext_i     (irq_m_ext_i),
    .irq_m_timer_i   (irq_m_timer_i),
    .irq_m_soft_i    (irq_m_soft_i),

    .instret_i       (instret_i),

    .mstatus_o       (mstatus),
    .mie_o           (mie),
    .mip_o           (mip),
    .medeleg_o       (medeleg),
    .mideleg_o       (mideleg),
    .mepc_o          (mepc),
    .mtvec_o         (mtvec),
    .sepc_o          (sepc),
    .stvec_o         (stvec),

    // No coprocessor is attached, so no CSR is external yet (SPEC 10.2).
    .ext_csr_addr_o  (ext_csr_addr),
    .ext_csr_wdata_o (ext_csr_wdata),
    .ext_csr_we_o    (ext_csr_we),
    .ext_csr_rdata_i ('0)
  );

  s1_trap_unit #(
    .U_MODE_PRESENT (U_MODE_PRESENT),
    .S_MODE_PRESENT (S_MODE_PRESENT),
    .N_HW           (N_HW)
  ) u_trap_unit (
    .clk_i               (clk_i),
    .rst_ni              (rst_ni),

    .trap_valid_i        (trap_req_i.valid),
    .trap_is_interrupt_i (trap_req_i.is_irq),
    .trap_cause_i        (trap_req_i.exccode),
    .trap_tval_i         (trap_req_i.tval),
    .trap_pc_i           (trap_req_i.epc),
    .mret_valid_i        (mret_i),
    .sret_valid_i        (1'b0),          // the core has no SRET: it decodes as illegal

    .mstatus_rdata_i     (mstatus),
    .medeleg_rdata_i     (medeleg),
    .mideleg_rdata_i     (mideleg),
    .mepc_rdata_i        (mepc),
    .mtvec_rdata_i       (mtvec),
    .sepc_rdata_i        (sepc),
    .stvec_rdata_i       (stvec),

    .hw_we_o             (hw_we),
    .hw_addr_o           (hw_addr),
    .hw_wdata_o          (hw_wdata),

    .redirect_valid_o    (redirect_valid),
    .redirect_pc_o       (redirect_pc),
    .priv_mode_o         (priv)
  );

  s1_irq_prio #(
    .S_MODE_PRESENT (S_MODE_PRESENT)
  ) u_irq_prio (
    .mip_i         (mip),
    .mie_i         (mie),
    .mideleg_i     (mideleg),
    .mstatus_mie_i (mstatus[MSTATUS_MIE]),
    .mstatus_sie_i (mstatus[MSTATUS_SIE]),
    .priv_i        (priv),
    .irq_valid_o   (irq_valid_o),
    .irq_code_o    (irq_code_o)
  );

  // The trap unit answers a trap request with its vector in the same cycle;
  // WB uses it only then.  An MRET goes to mepc, which WB selects itself.
  assign trap_vec_o = redirect_pc;
  assign mepc_o     = mepc;

  assign priv_o = priv;

  // MPRV makes loads and stores run at mstatus.MPP's privilege.  It only
  // exists with U-mode; without it the legaliser holds MPRV at zero.
  assign priv_data_o = (U_MODE_PRESENT && mstatus[MSTATUS_MPRV])
                     ? priv_lvl_e'(mstatus[MSTATUS_MPP +: 2])
                     : priv;

  // csr_re_i: a read has no side effect here, so "will read" changes nothing.
  // redirect_valid: WB derives the same fact from the trap and MRET it sent.
  logic unused_ok;
  assign unused_ok = ^{csr_re_i, redirect_valid, ext_csr_addr, ext_csr_wdata, ext_csr_we};

endmodule : s1_csr
