// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// s1_lsu_controller : blocking scalar load/store controller          [WIP -- R-02]
//
// One access at a time over I2 MEM-REQ: IDLE -> ISSUE -> WAIT_RSP.  Alignment
// and PMA are checked combinationally in ISSUE; a refused access completes
// through the same response handshake as a successful one.
//
// NOT part of the assembled core.  s1_core's load/store path is s1_mem, which
// issues one access per cycle and shares the bus port with its store buffer;
// this controller is blocking and owns the port outright, so the two cannot be
// swapped.  The reusable half is s1_lsu_datapath.  Which of the two designs
// R-02 keeps is still an open decision (docs/modules/s1_lsu_controller.md).
//
// The request uses the core's own types: s1_pkg::ls_size_e for the size and
// `lsu_signed_i` in the sense of decoded_op_t.mem_signed (1 = sign-extend).
//
// Reference: SPEC sections 7.3, 11 and 14; INTERFACES.md section 2.
// Contract: docs/modules/s1_lsu_controller.md.
// Testbench: verif/unit/tb_s1_lsu_controller.sv.
// =============================================================================

module s1_lsu_controller
  import s1_pkg::*;
(
  input  logic                  clk_i,
  input  logic                  rst_ni,
  input  logic                  lsu_valid_i,
  output logic                  lsu_ready_o,
  input  logic [XLEN-1:0]      lsu_addr_i,
  input  logic [XLEN-1:0]      lsu_wdata_i,
  input  ls_size_e              lsu_size_i,
  input  logic                  lsu_write_i,
  input  logic                  lsu_signed_i,    // loads: 1 = sign-extend (mem_signed)
  input  priv_lvl_e             lsu_mode_i,
  input  logic [MEM_ID_W-1:0] lsu_id_i,

  output logic                  check_valid_o,
  output logic [XLEN-1:0]      check_addr_o,
  output logic [2:0]            check_size_o,
  output logic                  check_write_o,
  output priv_lvl_e             check_mode_o,
  input  logic                  pma_allow_i,
  input  logic [5:0]            pma_fault_code_i,

  output logic                  mem_req_valid_o,
  input  logic                  mem_req_ready_i,
  output mem_req_t              mem_req_o,
  input  logic                  mem_rsp_valid_i,
  output logic                  mem_rsp_ready_o,
  input  mem_rsp_t              mem_rsp_i,

  output logic                  lsu_resp_valid_o,
  input  logic                  lsu_resp_ready_i,
  output logic [XLEN-1:0]      lsu_rdata_o,
  output logic                  lsu_fault_o,
  output logic [5:0]            lsu_fault_code_o,
  output logic [XLEN-1:0]      lsu_fault_addr_o
);

  typedef enum logic [2:0] {
    // Checks are combinational and the response is held by response_pending_q.
    ST_IDLE, ST_ISSUE, ST_WAIT_RSP
  } state_e;

  state_e state_q, state_d;
  logic [XLEN-1:0] addr_q, wdata_q;
  ls_size_e size_q;
  logic write_q, signed_q;
  priv_lvl_e mode_q;
  logic [MEM_ID_W-1:0] id_q;
  logic [XLEN-1:0] response_data_q;
  logic response_fault_q;
  logic [5:0] response_fault_code_q;
  logic [XLEN-1:0] response_fault_addr_q;
  logic response_pending_q;
  logic alignment_ok;
  logic access_ok;
  logic [XLEN/8-1:0] mem_be;
  logic [XLEN-1:0] mem_wdata, load_data;

  s1_lsu_datapath datapath (
    .addr_i          (addr_q[2:0]),
    .store_data_i    (wdata_q),
    .size_i          (size_q),
    .load_signed_i   (signed_q),
    .response_data_i (mem_rsp_i.rdata),
    .alignment_ok_o  (alignment_ok),
    .mem_be_o        (mem_be),
    .mem_wdata_o     (mem_wdata),
    .load_data_o     (load_data)
  );

  always_comb begin
    // A separate CHECK cycle is unnecessary because all access checks are combinational.
    access_ok = alignment_ok && pma_allow_i;
    state_d = state_q;
    case (state_q)
      ST_IDLE: if (lsu_valid_i) state_d = ST_ISSUE;
      ST_ISSUE: if (!access_ok || mem_req_ready_i) state_d = ST_WAIT_RSP;
      ST_WAIT_RSP: if (response_pending_q && lsu_resp_ready_i) state_d = ST_IDLE;
      default: state_d = ST_IDLE;
    endcase
  end
 
  always_comb begin
    lsu_ready_o = (state_q == ST_IDLE);
    check_valid_o = (state_q == ST_ISSUE);
    check_addr_o = addr_q;
    check_size_o = 3'(size_q);
    check_write_o = write_q;
    check_mode_o = mode_q;

    mem_req_valid_o = (state_q == ST_ISSUE) && access_ok;
    mem_req_o = '0;
    mem_req_o.addr = addr_q;
    mem_req_o.we = write_q;
    mem_req_o.be = mem_be;
    mem_req_o.wdata = mem_wdata;
    mem_req_o.size = 3'(size_q);
    mem_req_o.mode = mode_q;
    mem_req_o.id = id_q;

    // Only the matching transaction may be consumed; unrelated responses must remain visible.
    mem_rsp_ready_o = (state_q == ST_WAIT_RSP) && !response_pending_q &&
                      (!mem_rsp_valid_i || mem_rsp_i.id == id_q);
    lsu_resp_valid_o = response_pending_q;
    lsu_rdata_o = response_data_q;
    lsu_fault_o = response_fault_q;
    lsu_fault_code_o = response_fault_code_q;
    lsu_fault_addr_o = response_fault_addr_q;
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= ST_IDLE;
      addr_q <= '0;
      wdata_q <= '0;
      size_q <= LS_BYTE;
      write_q <= 1'b0;
      signed_q <= 1'b0;
      mode_q <= PRIV_M;
      id_q <= '0;
      response_data_q <= '0;
      response_fault_q <= 1'b0;
      response_fault_code_q <= '0;
      response_fault_addr_q <= '0;
      response_pending_q <= 1'b0;
    end else begin
      state_q <= state_d;

      if (state_q == ST_IDLE && lsu_valid_i) begin
        // The request must remain stable while memory and the core respond independently.
        addr_q <= lsu_addr_i;
        wdata_q <= lsu_wdata_i;
        size_q <= lsu_size_i;
        write_q <= lsu_write_i;
        signed_q <= lsu_signed_i;
        mode_q <= lsu_mode_i;
        id_q <= lsu_id_i;
      end

      if (state_q == ST_ISSUE && !access_ok) begin
        // Faults complete through the same response handshake as successful accesses.
        response_data_q <= '0;
        response_fault_q <= 1'b1;
        response_fault_addr_q <= addr_q;
        if (!alignment_ok) begin
          // The operation type selects the architectural misalignment exception.
          response_fault_code_q <= write_q ? EXC_STORE_ADDR_MISALIGNED :
                                              EXC_LOAD_ADDR_MISALIGNED;
        end else begin
          // A PMA-specific code is more informative than the generic access fault.
          response_fault_code_q <= (pma_fault_code_i != 0) ?
                                   pma_fault_code_i :
                                   (write_q ? EXC_STORE_ACCESS_FAULT :
                                              EXC_LOAD_ACCESS_FAULT);
        end
        response_pending_q <= 1'b1;
      end

      if (state_q == ST_WAIT_RSP && !response_pending_q &&
          mem_rsp_valid_i && mem_rsp_i.id == id_q) begin
        // Capture the result before exposing it so backpressure cannot change it.
        response_data_q <= write_q ? '0 : load_data;
        response_fault_q <= mem_rsp_i.err;
        response_fault_code_q <= mem_rsp_i.err ?
                                 (write_q ? EXC_STORE_ACCESS_FAULT :
                                            EXC_LOAD_ACCESS_FAULT) : '0;
        response_fault_addr_q <= addr_q;
        response_pending_q <= 1'b1;
      end

      if (response_pending_q && lsu_resp_ready_i) begin
        // The core has consumed the response, so the single-entry result slot is free.
        response_pending_q <= 1'b0;
        response_fault_q <= 1'b0;
        response_fault_code_q <= '0;
      end
    end
  end

  // errcode: its encoding is undefined in I2; `err` alone decides the fault.
  logic unused_rsp;
  assign unused_rsp = ^{mem_rsp_i.errcode};

endmodule
