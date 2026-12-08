// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// =============================================================================
// tb_s1_decode_contract : what the rest of the core relies on from the decoder
//
// Two contracts that are invisible from the instruction tables but that the
// assembled core breaks without:
//
//   1. The address contract with s1_execute.  EX has no address adder of its
//      own: every memory address, and the JALR target, is the ALU result
//      rs1 + imm.  So every instruction that addresses memory must decode to
//      ALU_ADD with operand B = imm -- with imm = 0 for LR, SC, AMO and CBO,
//      whose address is rs1 alone.  If op2_is_imm is clear, EX adds rs2 (the
//      DATA operand of an SC or AMO) into the address.
//
//   2. The build switches.  A core with no multiplier/divider attached, and
//      nothing to execute cache-block operations, must refuse RV64M and
//      Zicbom/Zicboz rather than decode them: RV64M would stall EX for ever and
//      CBO.ZERO would retire having zeroed nothing.
//
// Included by verif/unit/tb_s1_decode.sv inside the testbench module; it uses
// that module's DUT outputs, encoders and scoreboard tasks.
// =============================================================================

  // Operand routing every memory-addressing instruction must have.
  task automatic expect_address_from_alu(logic [XLEN-1:0] exp_imm);
    check_field("alu_op is ADD",  dec_mxif_on.alu_op,     ALU_ADD);
    check_field("op2_is_imm",     dec_mxif_on.op2_is_imm, 1'b1);
    check_field("op1 is rs1",     dec_mxif_on.op1_is_pc,  1'b0);
    check_field("imm",            dec_mxif_on.imm,        exp_imm);
    check_field("rs1_re",         dec_mxif_on.rs1_re,     1'b1);
  endtask

  // Illegal on the build that has neither unit, and nothing of it left behind.
  task automatic expect_refused_on_base();
    check_field("base.illegal", dec_base.illegal, 1'b1);
    check_field("base.unit",    dec_base.unit,    UNIT_NONE);
    check_field("base.rd_we",   dec_base.rd_we,   1'b0);
    check_field("base.rs1_re",  dec_base.rs1_re,  1'b0);
    check_field("base.rs2_re",  dec_base.rs2_re,  1'b0);
  endtask

  task automatic test_core_contracts();
    // funct5 of the eleven atomics: LR, SC, SWAP, ADD, XOR, AND, OR, MIN, MAX, MINU, MAXU.
    logic [4:0] amo_f5 [11];
    logic [2:0] muldiv_f3_32 [5];
    logic [11:0] cbo_imm [4];
    amo_f5       = '{5'b00010, 5'b00011, 5'b00001, 5'b00000, 5'b00100, 5'b01100,
                     5'b01000, 5'b10000, 5'b10100, 5'b11000, 5'b11100};
    muldiv_f3_32 = '{3'b000, 3'b100, 3'b101, 3'b110, 3'b111};
    cbo_imm      = '{12'h000, 12'h001, 12'h002, 12'h004};

    // ==========================================================================
    // 1. Address contract
    // ==========================================================================
    for (int unsigned w = 2; w <= 3; w++) begin             // .w and .d
      for (int unsigned k = 0; k < 11; k++) begin
        cur_test = $sformatf("address contract: atomic funct5=%05b width=%0d", amo_f5[k], w);
        // LR takes no rs2; every other atomic carries its data in rs2 = x12.
        instr = enc_amo(amo_f5[k], 1'b0, 1'b0, (k == 0) ? 5'd0 : 5'd12, 5'd10, 3'(w), 5'd11); #1;
        check_field("legal", dec_mxif_on.illegal, 1'b0);
        expect_address_from_alu('0);
        check_field("rs2 is data, read unless LR", dec_mxif_on.rs2_re, (k != 0));
      end
    end

    for (int unsigned f3 = 0; f3 < 7; f3++) begin           // LB LH LW LD LBU LHU LWU
      cur_test = $sformatf("address contract: load funct3=%03b", f3);
      instr = enc_i(12'hFF8, 5'd10, 3'(f3), 5'd11, OP_LOAD); #1;
      check_field("legal", dec_mxif_on.illegal, 1'b0);
      expect_address_from_alu({{(XLEN-12){1'b1}}, 12'hFF8});
    end

    for (int unsigned f3 = 0; f3 < 4; f3++) begin           // SB SH SW SD
      cur_test = $sformatf("address contract: store funct3=%03b", f3);
      instr = enc_s(12'h7F0, 5'd12, 5'd10, 3'(f3), OP_STORE); #1;
      check_field("legal", dec_mxif_on.illegal, 1'b0);
      expect_address_from_alu(XLEN'(12'h7F0));
    end

    cur_test = "address contract: jalr";
    instr = enc_i(12'h010, 5'd10, 3'b000, 5'd1, OP_JALR); #1;
    expect_address_from_alu(XLEN'(12'h010));

    for (int unsigned k = 0; k < 4; k++) begin
      cur_test = $sformatf("address contract: cbo imm=%03h", cbo_imm[k]);
      instr = enc_i(cbo_imm[k], 5'd10, 3'b010, 5'd0, OP_MISC_MEM); #1;
      check_field("legal with ZICBO_EN", dec_mxif_on.illegal, 1'b0);
      expect_address_from_alu('0);
    end

    // ==========================================================================
    // 2. Build switches: RV64M_EN = 0, ZICBO_EN = 0 (and no coprocessor)
    // ==========================================================================
    for (int unsigned f3 = 0; f3 < 8; f3++) begin           // MUL .. REMU
      cur_test = $sformatf("no multiplier: OP funct3=%03b", f3);
      instr = enc_r(7'b0000001, 5'd3, 5'd2, 3'(f3), 5'd1, OP_OP); #1;
      check_field("legal with RV64M_EN", dec_mxif_on.illegal, 1'b0);
      expect_refused_on_base();
    end
    for (int unsigned k = 0; k < 5; k++) begin              // MULW DIVW DIVUW REMW REMUW
      cur_test = $sformatf("no multiplier: OP-32 funct3=%03b", muldiv_f3_32[k]);
      instr = enc_r(7'b0000001, 5'd3, 5'd2, muldiv_f3_32[k], 5'd1, OP_OP_32); #1;
      check_field("legal with RV64M_EN", dec_mxif_on.illegal, 1'b0);
      expect_refused_on_base();
    end
    for (int unsigned k = 0; k < 4; k++) begin
      cur_test = $sformatf("no cache-block unit: cbo imm=%03h", cbo_imm[k]);
      instr = enc_i(cbo_imm[k], 5'd10, 3'b010, 5'd0, OP_MISC_MEM); #1;
      expect_refused_on_base();
    end

    // The switches remove those two groups and nothing else: the base integer
    // ISA, atomics, FENCE and Zicsr still decode on the same build.
    cur_test = "base build still decodes add";
    instr = enc_r(7'b0000000, 5'd3, 5'd2, 3'b000, 5'd1, OP_OP); #1;
    check_field("base.illegal", dec_base.illegal, 1'b0);
    check_field("base.unit",    dec_base.unit,    UNIT_ALU);
    cur_test = "base build still decodes sub (funct7 next to MULDIV)";
    instr = enc_r(7'b0100000, 5'd3, 5'd2, 3'b000, 5'd1, OP_OP); #1;
    check_field("base.illegal", dec_base.illegal, 1'b0);
    check_field("base.alu_op",  dec_base.alu_op,  ALU_SUB);
    cur_test = "base build still decodes amoadd.d";
    instr = enc_amo(5'b00000, 1'b0, 1'b0, 5'd12, 5'd10, 3'b011, 5'd11); #1;
    check_field("base.illegal", dec_base.illegal, 1'b0);
    check_field("base.amo_op",  dec_base.amo_op,  AMO_ADD);
    cur_test = "base build still decodes fence and fence.i";
    instr = enc_i(12'h000, 5'd0, 3'b000, 5'd0, OP_MISC_MEM); #1;
    check_field("base.sys_op", dec_base.sys_op, SYS_FENCE);
    instr = enc_i(12'h000, 5'd0, 3'b001, 5'd0, OP_MISC_MEM); #1;
    check_field("base.sys_op", dec_base.sys_op, SYS_FENCE_I);
    cur_test = "base build still decodes csrrw";
    instr = {12'h300, 5'd12, 3'b001, 5'd5, OP_SYSTEM}; #1;
    check_field("base.illegal", dec_base.illegal, 1'b0);
    check_field("base.csr_op",  dec_base.csr_op,  CSR_RW);
  endtask
