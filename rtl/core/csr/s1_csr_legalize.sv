// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// s1_csr_legalize : WARL field legalisation, by CSR address         [COMPLETE]
//
// A WARL field accepts any write but only ever holds a legal value.  WPRI is
// already handled by s1_csr_file's write mask; what is left is the handful of
// fields whose legal set depends on the value or on the build:
//
//   mtvec / stvec  MODE 0 (Direct) and 1 (Vectored) are supported.  A write of a
//                  reserved MODE keeps the MODE the register already has and
//                  still writes BASE.
//   mstatus.MPP    only a privilege mode this build has.  Anything else becomes
//                  the lowest mode present -- U with U-mode, otherwise M, which
//                  makes MPP read as M on a machine-mode-only build.
//   mstatus.MPRV   exists only with U-mode; otherwise read-only zero.
//
// Only CSRs flagged `warl: true` in core_csr.yaml are routed through here.
//
// Reference: SPEC section 10.2; privileged spec (mtvec, mstatus).
// Contract: docs/modules/s1_csr_legalize.md.  Tested through tb_s1_csr_file.
// =============================================================================

module s1_csr_legalize
  import s1_pkg::*;
  import s1_csr_pkg::*;
#(
  parameter bit U_MODE_PRESENT = 1'b0,
  parameter bit S_MODE_PRESENT = 1'b0
) (
  input  logic [11:0]     csr_addr_i,
  input  logic [XLEN-1:0] wdata_i,        // already masked for WPRI by s1_csr_file
  input  logic [XLEN-1:0] old_i,          // the value the CSR holds now

  output logic [XLEN-1:0] legal_wdata_o
);

  localparam int unsigned TVEC_MODE_W  = 2;
  localparam logic [1:0]  TVEC_DIRECT  = 2'b00;
  localparam logic [1:0]  TVEC_VECTORED = 2'b01;

  localparam int unsigned MSTATUS_MPP  = 11;   // [12:11]
  localparam int unsigned MSTATUS_MPRV = 17;

  logic [1:0] mpp;
  logic       mpp_legal;

  assign mpp       = wdata_i[MSTATUS_MPP +: 2];
  assign mpp_legal = (mpp == PRIV_M)
                  || (U_MODE_PRESENT && (mpp == PRIV_U))
                  || (S_MODE_PRESENT && (mpp == PRIV_S));

  always_comb begin
    legal_wdata_o = wdata_i;

    unique case (csr_addr_i)
      CSR_MTVEC, CSR_STVEC: begin
        if (!(wdata_i[TVEC_MODE_W-1:0] inside {TVEC_DIRECT, TVEC_VECTORED})) begin
          legal_wdata_o[TVEC_MODE_W-1:0] = old_i[TVEC_MODE_W-1:0];
        end
      end
      CSR_MSTATUS: begin
        if (!mpp_legal) begin
          legal_wdata_o[MSTATUS_MPP +: 2] = U_MODE_PRESENT ? PRIV_U : PRIV_M;
        end
        if (!U_MODE_PRESENT) begin
          legal_wdata_o[MSTATUS_MPRV] = 1'b0;
        end
      end
      default: legal_wdata_o = wdata_i;
    endcase
  end

  // Only the MODE bits of the old value are needed.
  logic unused_old;
  assign unused_old = ^{old_i[XLEN-1:TVEC_MODE_W]};

endmodule : s1_csr_legalize
