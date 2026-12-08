// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// s1_lsu_datapath : scalar load/store byte-lane datapath              [WIP -- R-02]
//
// Purely combinational logic for transfer sizing, natural-alignment checking,
// store byte enables, store lane placement, and load extension.
//
// The access is described the way the rest of the core describes it: the size
// is s1_pkg::ls_size_e and the extension is `load_signed_i`, the same sense as
// decoded_op_t.mem_signed and ex_mem_t.mem_signed (1 = sign-extend).  One
// convention for one fact: an "unsigned" flag here against a "signed" flag from
// the decoder is a sign error waiting for the day the two are wired together.
//
// Handles accesses inside one 8-byte beat.  s1_mem, which owns the load/store
// path of the assembled core, also splits accesses that cross a beat.
//
// Reference: SPEC sections 7.3, 11 and 14.  Contract: docs/modules/s1_lsu_datapath.md.
// Tested through verif/unit/tb_s1_lsu_controller.sv.
// =============================================================================

module s1_lsu_datapath
  import s1_pkg::*;
(
  // Only the low address bits select byte lanes.
  input  logic [2:0]      addr_i,
  input  logic [XLEN-1:0] store_data_i,
  input  ls_size_e        size_i,
  input  logic            load_signed_i,     // 1 = sign-extend (mem_signed)
  input  logic [XLEN-1:0] response_data_i,

  output logic             alignment_ok_o,
  output logic [XLEN/8-1:0] mem_be_o,
  output logic [XLEN-1:0]   mem_wdata_o,
  output logic [XLEN-1:0]   load_data_o
);

  localparam int unsigned BYTE_LANES = XLEN / 8;

  logic [BYTE_LANES-1:0] transfer_mask;
  logic [XLEN-1:0]       shifted_response;
  logic [XLEN-1:0]       replicated_store;

  always_comb begin
    alignment_ok_o = 1'b1;
    transfer_mask = '0;

    unique case (size_i)
      LS_BYTE: begin
        transfer_mask = {{(BYTE_LANES-1){1'b0}}, 1'b1};
        alignment_ok_o = 1'b1;
      end
      LS_HALF: begin
        transfer_mask = {{(BYTE_LANES-2){1'b0}}, 2'b11};
        alignment_ok_o = (addr_i[0] == 1'b0);
      end
      LS_WORD: begin
        transfer_mask = {{(BYTE_LANES-4){1'b0}}, 4'b1111};
        alignment_ok_o = (addr_i[1:0] == 2'b00);
      end
      LS_DOUBLE: begin
        transfer_mask = {BYTE_LANES{1'b1}};
        alignment_ok_o = (addr_i[2:0] == 3'b000);
      end
    endcase

    // Byte enables select the active lanes, so store data need not be shifted into position.
    mem_be_o = transfer_mask << addr_i[2:0];
    replicated_store = '0;
    unique case (size_i)
      // Replication replaces the variable-width store-data barrel shifter.
      LS_BYTE:   replicated_store = {8{store_data_i[7:0]}};
      LS_HALF:   replicated_store = {4{store_data_i[15:0]}};
      LS_WORD:   replicated_store = {2{store_data_i[31:0]}};
      LS_DOUBLE: replicated_store = store_data_i;
    endcase
    mem_wdata_o = replicated_store;

    // Unlike stores, loads must move the addressed lane to bit zero before extension.
    shifted_response = response_data_i >> (addr_i[2:0] * 8);
    load_data_o = '0;
    unique case (size_i)
      // Extension is selected by the instruction so LB and LBU share the datapath.
      LS_BYTE:   load_data_o = {{(XLEN-8){load_signed_i & shifted_response[7]}},
                                shifted_response[7:0]};
      LS_HALF:   load_data_o = {{(XLEN-16){load_signed_i & shifted_response[15]}},
                                shifted_response[15:0]};
      LS_WORD:   load_data_o = {{(XLEN-32){load_signed_i & shifted_response[31]}},
                                shifted_response[31:0]};
      // A doubleword fills the register: there is nothing to extend.
      LS_DOUBLE: load_data_o = shifted_response;
    endcase
  end

endmodule
