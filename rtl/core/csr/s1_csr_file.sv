// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// s1_csr_file : address-decoded CSR storage                          [COMPLETE]
//
// The address decoder is generated, not hand-written (SPEC 10.2):
// gen/s1_csr_gen.py turns rtl/core/defines/core_csr.yaml into
// s1_csr_pkg::CSR_TABLE, and this module is a generic machine over that table.
// Adding a CSR is a YAML edit and a regenerate; this file does not change.
//
// Two ports, because the pipeline reads and writes a CSR in different stages:
//
//   query   from EX.  Side-effect free and answered in the same cycle: the
//           value, and whether the access is legal.
//   commit  from WB.  The only software write, never speculative.
//
// s1_id serialises CSR instructions: one enters EX only when everything older
// has committed.  So no instruction can write a CSR between the two, and the
// value EX read is still the value when WB writes.  (Younger instructions do
// follow right behind it; a younger CSR instruction waits in its turn.)
//
//   WPRI  a write changes only the write_mask bits; the rest keep their value.
//   WARL  CSRs flagged `warl` go through s1_csr_legalize.
//   Access legality follows rtl/core/csr/csr_access_matrix.md.
//
// Three reads do not come from storage (see core_csr.yaml): mhartid and the
// misa letters are parameters, and mip's machine bits are the interrupt lines.
// mcycle and minstret are stored here and advanced here.
//
// Reference: SPEC section 10.2.  Contract: docs/modules/s1_csr_file.md.
// Testbench: verif/unit/tb_s1_csr_file.sv.
// =============================================================================

module s1_csr_file
  import s1_pkg::*;
  import s1_csr_pkg::*;
#(
  parameter bit                U_MODE_PRESENT = 1'b0,
  parameter bit                S_MODE_PRESENT = 1'b0,
  parameter int unsigned       PMP_REGIONS    = 0,
  parameter logic [XLEN-1:0]   HART_ID        = '0,
  parameter logic [MISA_W-1:0] MISA_EXT       = MISA_I,
  // Hardware write ports: trap entry updates four CSRs on one clock edge.
  parameter int unsigned       N_HW           = 4
) (
  input  logic                        clk_i,
  input  logic                        rst_ni,

  // ---- Query, from EX ------------------------------------------------------
  input  logic [11:0]                 csr_addr_i,
  input  logic                        csr_we_i,       // the instruction will write
  input  priv_lvl_e                   priv_i,
  output logic [XLEN-1:0]             csr_rdata_o,
  output logic                        csr_illegal_o,

  // ---- Commit, from WB -----------------------------------------------------
  input  csr_upd_t                    commit_i,

  // ---- Hardware writes (s1_trap_unit).  They beat a software write. -------
  input  logic [N_HW-1:0]             hw_we_i,
  input  logic [N_HW-1:0][11:0]       hw_addr_i,
  input  logic [N_HW-1:0][XLEN-1:0]   hw_wdata_i,

  // ---- Machine interrupt lines, level-sensitive (INTERFACES.md I7) --------
  input  logic                        irq_m_ext_i,
  input  logic                        irq_m_timer_i,
  input  logic                        irq_m_soft_i,

  // ---- One instruction retired this cycle ----------------------------------
  input  logic                        instret_i,

  // ---- Current values, for the trap unit and the interrupt picker ---------
  output logic [XLEN-1:0]             mstatus_o,
  output logic [XLEN-1:0]             mie_o,
  output logic [XLEN-1:0]             mip_o,
  output logic [XLEN-1:0]             medeleg_o,
  output logic [XLEN-1:0]             mideleg_o,
  output logic [XLEN-1:0]             mepc_o,
  output logic [XLEN-1:0]             mtvec_o,
  output logic [XLEN-1:0]             sepc_o,
  output logic [XLEN-1:0]             stvec_o,

  // ---- External CSR port: a coprocessor owns its own CSRs (SPEC 10.2) -----
  output logic [11:0]                 ext_csr_addr_o,
  output logic [XLEN-1:0]             ext_csr_wdata_o,
  output logic                        ext_csr_we_o,
  input  logic [XLEN-1:0]             ext_csr_rdata_i
);

  localparam int unsigned IDX_W = $clog2(NUM_CSRS);

  // mip / mie bit positions of the machine interrupts (privileged spec).
  localparam int unsigned IRQ_MSI = 3;
  localparam int unsigned IRQ_MTI = 7;
  localparam int unsigned IRQ_MEI = 11;

  // mcountinhibit bit positions.
  localparam int unsigned INHIBIT_CY = 0;
  localparam int unsigned INHIBIT_IR = 2;

  localparam int unsigned MSTATUS_MPP = 11;   // [12:11]

  // ---------------------------------------------------------------------------
  // Table lookups.  All of these fold to constants or small muxes: the table
  // is a localparam.
  // ---------------------------------------------------------------------------
  function automatic logic [IDX_W-1:0] index_of(input logic [11:0] addr);
    index_of = '0;
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      if (CSR_TABLE[i].addr == addr) index_of = IDX_W'(i);
    end
  endfunction

  function automatic logic has_entry(input logic [11:0] addr);
    has_entry = 1'b0;
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      if (CSR_TABLE[i].addr == addr) has_entry = 1'b1;
    end
  endfunction

  // An alias (presence alias_of) reads and writes the CSR it is a view of.
  function automatic logic [IDX_W-1:0] store_of(input logic [IDX_W-1:0] i);
    store_of = (CSR_TABLE[i].presence == CSR_PRESENT_ALIAS) ? index_of(CSR_TABLE[i].view_addr)
                                                            : i;
  endfunction

  function automatic logic [XLEN-1:0] wmask_of(input logic [IDX_W-1:0] i);
    wmask_of = XLEN'(CSR_TABLE[i].write_mask
                    | (S_MODE_PRESENT ? CSR_TABLE[i].wmask_if_s : 64'h0));
  endfunction

  function automatic logic [XLEN-1:0] ro_const_of(input logic [IDX_W-1:0] i);
    ro_const_of = XLEN'(CSR_TABLE[i].ro_const
                       | (U_MODE_PRESENT ? CSR_TABLE[i].ro_const_if_u : 64'h0)
                       | (S_MODE_PRESENT ? CSR_TABLE[i].ro_const_if_s : 64'h0));
  endfunction

  function automatic logic [XLEN-1:0] view_mask_of(input logic [IDX_W-1:0] i);
    view_mask_of = (CSR_TABLE[i].presence == CSR_PRESENT_ALIAS) ? XLEN'(CSR_TABLE[i].view_mask)
                                                                : '1;
  endfunction

  function automatic logic gated_off(input logic [IDX_W-1:0] i);
    gated_off = (CSR_TABLE[i].gate_u   && !U_MODE_PRESENT)
             || (CSR_TABLE[i].gate_s   && !S_MODE_PRESENT)
             || (CSR_TABLE[i].gate_pmp && (PMP_REGIONS == 0));
  endfunction

  localparam logic [IDX_W-1:0] IDX_MSTATUS       = index_of(CSR_MSTATUS);
  localparam logic [IDX_W-1:0] IDX_MISA          = index_of(CSR_MISA);
  localparam logic [IDX_W-1:0] IDX_MHARTID       = index_of(CSR_MHARTID);
  localparam logic [IDX_W-1:0] IDX_MIE           = index_of(CSR_MIE);
  localparam logic [IDX_W-1:0] IDX_MIP           = index_of(CSR_MIP);
  localparam logic [IDX_W-1:0] IDX_MEDELEG       = index_of(CSR_MEDELEG);
  localparam logic [IDX_W-1:0] IDX_MIDELEG       = index_of(CSR_MIDELEG);
  localparam logic [IDX_W-1:0] IDX_MEPC          = index_of(CSR_MEPC);
  localparam logic [IDX_W-1:0] IDX_MTVEC         = index_of(CSR_MTVEC);
  localparam logic [IDX_W-1:0] IDX_SEPC          = index_of(CSR_SEPC);
  localparam logic [IDX_W-1:0] IDX_STVEC         = index_of(CSR_STVEC);
  localparam logic [IDX_W-1:0] IDX_MCYCLE        = index_of(CSR_MCYCLE);
  localparam logic [IDX_W-1:0] IDX_MINSTRET      = index_of(CSR_MINSTRET);
  localparam logic [IDX_W-1:0] IDX_MCOUNTINHIBIT = index_of(CSR_MCOUNTINHIBIT);

  // index_of answers 0 for an address the table does not decode, which would
  // silently alias another CSR.  The ones this file names must be there.
  if (!(has_entry(CSR_MSTATUS) && has_entry(CSR_MISA) && has_entry(CSR_MHARTID)
        && has_entry(CSR_MIE) && has_entry(CSR_MIP) && has_entry(CSR_MEDELEG)
        && has_entry(CSR_MIDELEG) && has_entry(CSR_MEPC) && has_entry(CSR_MTVEC)
        && has_entry(CSR_SEPC) && has_entry(CSR_STVEC) && has_entry(CSR_MCYCLE)
        && has_entry(CSR_MINSTRET) && has_entry(CSR_MCOUNTINHIBIT))) begin : g_missing_csr
    $error("s1_csr_file: core_csr.yaml no longer decodes a CSR this module depends on");
  end

  // ---------------------------------------------------------------------------
  // Storage.  CSRs are architectural registers, not a bulk memory: trap entry
  // writes four of them on one edge and EX reads combinationally, neither of
  // which a one-cycle SRAM can serve.  So these are flops, not meds_s1_sram.
  // ---------------------------------------------------------------------------
  logic [NUM_CSRS-1:0][XLEN-1:0] csr_q;

  // Machine-level pending bits are the interrupt lines themselves; only the
  // supervisor-level bits of mip are stored.
  logic [XLEN-1:0] irq_lines, mip_full;

  always_comb begin
    irq_lines          = '0;
    irq_lines[IRQ_MSI] = irq_m_soft_i;
    irq_lines[IRQ_MTI] = irq_m_timer_i;
    irq_lines[IRQ_MEI] = irq_m_ext_i;
  end
  assign mip_full = csr_q[IDX_MIP] | irq_lines;

  // ---------------------------------------------------------------------------
  // Query (EX)
  // ---------------------------------------------------------------------------
  logic             q_hit, q_legal, q_ext;
  logic [IDX_W-1:0] q_idx, q_store;
  logic [XLEN-1:0]  q_raw, q_val;

  always_comb begin
    q_hit = 1'b0;
    q_idx = '0;
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      if (CSR_TABLE[i].addr == csr_addr_i) begin
        q_hit = 1'b1;
        q_idx = IDX_W'(i);
      end
    end
  end

  assign q_store = store_of(q_idx);
  assign q_ext   = q_hit && (CSR_TABLE[q_idx].cls == CSR_CLASS_EXTERNAL);

  // Debug Mode is not implemented, so a debug-only CSR is always illegal.
  assign q_legal = q_hit && !gated_off(q_idx)
                && (priv_i >= CSR_TABLE[q_idx].min_priv)
                && !(csr_we_i && CSR_TABLE[q_idx].read_only)
                && !CSR_TABLE[q_idx].debug_only;

  assign csr_illegal_o = !q_legal;

  always_comb begin
    q_raw = (q_store == IDX_MIP) ? mip_full : csr_q[q_store];
    q_val = (q_raw | ro_const_of(q_store)) & view_mask_of(q_idx);
    if (q_idx == IDX_MHARTID) q_val = HART_ID;
    if (q_idx == IDX_MISA)    q_val = q_val | XLEN'(MISA_EXT);
    if (q_ext)                q_val = ext_csr_rdata_i;
  end

  // A miss reads zero, never whatever entry 0 holds.
  assign csr_rdata_o = q_legal ? q_val : '0;

  // ---------------------------------------------------------------------------
  // Commit (WB).  WPRI first, then WARL: reserved bits are cleared before they
  // reach logic that does not expect them.
  // ---------------------------------------------------------------------------
  logic             c_hit, c_ext, c_wr;
  logic [IDX_W-1:0] c_idx, c_store;
  logic [XLEN-1:0]  c_wmask, c_masked, c_legal, c_final;

  always_comb begin
    c_hit = 1'b0;
    c_idx = '0;
    for (int unsigned i = 0; i < NUM_CSRS; i++) begin
      if (CSR_TABLE[i].addr == commit_i.addr) begin
        c_hit = 1'b1;
        c_idx = IDX_W'(i);
      end
    end
  end

  assign c_store  = store_of(c_idx);
  assign c_ext    = c_hit && (CSR_TABLE[c_idx].cls == CSR_CLASS_EXTERNAL);
  assign c_wr     = commit_i.we && c_hit && !c_ext;
  assign c_wmask  = wmask_of(c_idx);
  assign c_masked = commit_i.wdata & c_wmask;

  s1_csr_legalize #(
    .U_MODE_PRESENT (U_MODE_PRESENT),
    .S_MODE_PRESENT (S_MODE_PRESENT)
  ) u_legalize (
    .csr_addr_i    (commit_i.addr),
    .wdata_i       (c_masked),
    .old_i         (csr_q[c_store]),
    .legal_wdata_o (c_legal)
  );

  assign c_final = CSR_TABLE[c_idx].has_warl ? c_legal : c_masked;

  // The core does not store external CSR state: the request goes to the
  // coprocessor that owns the address (SPEC 19).
  assign ext_csr_addr_o  = commit_i.we ? commit_i.addr : csr_addr_i;
  assign ext_csr_wdata_o = commit_i.wdata;
  assign ext_csr_we_o    = commit_i.we && c_ext;

  // ---------------------------------------------------------------------------
  // State update
  // ---------------------------------------------------------------------------

  // mstatus.MPP must name a mode the build has, from reset on.
  function automatic logic [XLEN-1:0] reset_of(input logic [IDX_W-1:0] i);
    reset_of = XLEN'(CSR_TABLE[i].reset_val);
    if ((i == IDX_MSTATUS) && !U_MODE_PRESENT) begin
      reset_of[MSTATUS_MPP +: 2] = PRIV_M;
    end
  endfunction

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      for (int unsigned i = 0; i < NUM_CSRS; i++) begin
        csr_q[i] <= reset_of(IDX_W'(i));
      end
    end else begin
      // Counters first, so that a software write to one of them wins: the
      // instruction that writes minstret leaves the value it wrote.
      // mcountinhibit is read before this edge's write to it, so the
      // instruction that sets IR is still counted and the one that clears
      // it is not.
      if (!csr_q[IDX_MCOUNTINHIBIT][INHIBIT_CY]) begin
        csr_q[IDX_MCYCLE] <= csr_q[IDX_MCYCLE] + XLEN'(1);
      end
      if (instret_i && !csr_q[IDX_MCOUNTINHIBIT][INHIBIT_IR]) begin
        csr_q[IDX_MINSTRET] <= csr_q[IDX_MINSTRET] + XLEN'(1);
      end

      if (c_wr) begin
        csr_q[c_store] <= (csr_q[c_store] & ~c_wmask) | c_final;
      end

      // Last, so that trap entry beats a software write to the same CSR.
      for (int unsigned p = 0; p < N_HW; p++) begin
        for (int unsigned i = 0; i < NUM_CSRS; i++) begin
          if (hw_we_i[p] && (hw_addr_i[p] == CSR_TABLE[i].addr)) begin
            csr_q[i] <= hw_wdata_i[p];
          end
        end
      end
    end
  end

  assign mstatus_o = csr_q[IDX_MSTATUS];
  assign mie_o     = csr_q[IDX_MIE];
  assign mip_o     = mip_full;
  assign medeleg_o = csr_q[IDX_MEDELEG];
  assign mideleg_o = csr_q[IDX_MIDELEG];
  assign mepc_o    = csr_q[IDX_MEPC];
  assign mtvec_o   = csr_q[IDX_MTVEC];
  assign sepc_o    = csr_q[IDX_SEPC];
  assign stvec_o   = csr_q[IDX_STVEC];

endmodule : s1_csr_file
