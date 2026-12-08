// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// meds_s1_mem_lite_bridge : I2 MEM-REQ slave -> I4 AXI4-Lite master   [COMPLETE]
//
// The pipeline speaks MEM-REQ and every peripheral speaks AXI4-Lite.  In the
// full SoC the caches and the AXI4 backbone sit between the two.  A build with
// no caches still has to reach its peripherals, and this is the piece that
// lets it: one MEM-REQ access in, one AXI4-Lite read or write out.
//
// One access at a time, which is all I2 v1 allows (INTERFACES.md section 2):
//
//   IDLE  -> take a request
//   ADDR  -> present AR, or AW and W (in either order), until accepted
//   RESP  -> wait for R or B
//   DONE  -> hold the MEM-REQ response until the requester takes it
//
// Both sides carry 64-bit data with byte A on lane A mod 8, so data and
// strobes pass straight through.  Any AXI response other than OKAY becomes
// MEM-REQ `err`.
//
// Reference: INTERFACES.md sections 2 (I2) and 3 (I4).
// Contract: docs/modules/meds_s1_mem_lite_bridge.md.
// Testbench: verif/unit/tb_meds_s1_mem_lite_bridge.sv.
// =============================================================================

module meds_s1_mem_lite_bridge
  import s1_pkg::*;
  import meds_s1_lite_pkg::*;
(
  input  logic      clk_i,
  input  logic      rst_ni,

  // ---- I2 MEM-REQ, slave side -------------------------------------------------
  input  logic      mem_req_valid_i,
  output logic      mem_req_ready_o,
  input  mem_req_t  mem_req_i,
  output logic      mem_rsp_valid_o,
  input  logic      mem_rsp_ready_i,
  output mem_rsp_t  mem_rsp_o,

  // ---- I4 AXI4-Lite, master side ----------------------------------------------
  output lite_req_t lite_req_o,
  input  lite_rsp_t lite_rsp_i
);

  // AXI prot[0] is "privileged": everything above user mode.
  localparam int unsigned PROT_PRIVILEGED = 0;

  typedef enum logic [1:0] {
    ST_IDLE, ST_ADDR, ST_RESP, ST_DONE
  } state_e;

  state_e   state_q, state_d;
  mem_req_t req_q;
  logic     aw_done_q, w_done_q;       // write: which of AW / W has been accepted
  mem_rsp_t rsp_q;

  logic aw_fire, w_fire, ar_fire, b_fire, r_fire, addr_done;

  assign aw_fire = lite_req_o.aw_valid && lite_rsp_i.aw_ready;
  assign w_fire  = lite_req_o.w_valid  && lite_rsp_i.w_ready;
  assign ar_fire = lite_req_o.ar_valid && lite_rsp_i.ar_ready;
  assign b_fire  = lite_req_o.b_ready  && lite_rsp_i.b_valid;
  assign r_fire  = lite_req_o.r_ready  && lite_rsp_i.r_valid;

  // A write has left ADDR once both AW and W are through; a read, once AR is.
  assign addr_done = req_q.we ? ((aw_done_q || aw_fire) && (w_done_q || w_fire))
                              : ar_fire;

  always_comb begin
    state_d = state_q;
    unique case (state_q)
      ST_IDLE: if (mem_req_valid_i)   state_d = ST_ADDR;
      ST_ADDR: if (addr_done)         state_d = ST_RESP;
      ST_RESP: if (b_fire || r_fire)  state_d = ST_DONE;
      ST_DONE: if (mem_rsp_ready_i)   state_d = ST_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q   <= ST_IDLE;
      req_q     <= '0;
      aw_done_q <= 1'b0;
      w_done_q  <= 1'b0;
      rsp_q     <= '0;
    end else begin
      state_q <= state_d;

      if ((state_q == ST_IDLE) && mem_req_valid_i) begin
        req_q     <= mem_req_i;
        aw_done_q <= 1'b0;
        w_done_q  <= 1'b0;
      end

      if (aw_fire) aw_done_q <= 1'b1;
      if (w_fire)  w_done_q  <= 1'b1;

      if (b_fire) begin
        rsp_q.id      <= req_q.id;
        rsp_q.rdata   <= '0;
        rsp_q.err     <= (lite_rsp_i.b.resp != RESP_OKAY);
        rsp_q.errcode <= lite_rsp_i.b.resp;
      end
      if (r_fire) begin
        rsp_q.id      <= req_q.id;
        rsp_q.rdata   <= lite_rsp_i.r.data;
        rsp_q.err     <= (lite_rsp_i.r.resp != RESP_OKAY);
        rsp_q.errcode <= lite_rsp_i.r.resp;
      end
    end
  end

  // ---- I2 side ------------------------------------------------------------------
  assign mem_req_ready_o = (state_q == ST_IDLE);
  assign mem_rsp_valid_o = (state_q == ST_DONE);
  assign mem_rsp_o       = rsp_q;

  // ---- I4 side.  valid never depends on ready (R-C10). ---------------------------
  lite_ax_chan_t ax;
  always_comb begin
    ax                       = '0;
    ax.addr                  = req_q.addr[LITE_AW-1:0];
    ax.prot[PROT_PRIVILEGED] = (req_q.mode != PRIV_U);
  end

  always_comb begin
    lite_req_o          = '0;
    lite_req_o.aw       = ax;
    lite_req_o.ar       = ax;
    lite_req_o.w.data   = req_q.wdata;
    lite_req_o.w.strb   = req_q.be;
    lite_req_o.aw_valid = (state_q == ST_ADDR) &&  req_q.we && !aw_done_q;
    lite_req_o.w_valid  = (state_q == ST_ADDR) &&  req_q.we && !w_done_q;
    lite_req_o.ar_valid = (state_q == ST_ADDR) && !req_q.we;
    lite_req_o.b_ready  = (state_q == ST_RESP) &&  req_q.we;
    lite_req_o.r_ready  = (state_q == ST_RESP) && !req_q.we;
  end

  // size: AXI4-Lite has no size, the strobes say which bytes are written.
  // addr above LITE_AW: the peripheral subtree is 40 bits wide.
  logic unused_req;
  assign unused_req = ^{req_q.size, req_q.addr[XLEN-1:LITE_AW]};

endmodule : meds_s1_mem_lite_bridge
