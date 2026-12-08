// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// s1_dcache_basic : blocking 2-way write-back data cache            [WIP -- R-03]
// Contract: docs/modules/s1_dcache_basic.md

module s1_dcache_basic
  import s1_pkg::*;
#(
  parameter int unsigned SIZE_BYTES = 8192
) (
  input  logic     clk_i,
  input  logic     rst_ni,

  input  logic     lsu_req_valid_i,
  output logic     lsu_req_ready_o,
  input  mem_req_t lsu_req_i,
  output logic     lsu_rsp_valid_o,
  input  logic     lsu_rsp_ready_i,
  output mem_rsp_t lsu_rsp_o,

  output logic     mem_req_valid_o,
  input  logic     mem_req_ready_i,
  output mem_req_t mem_req_o,
  input  logic     mem_rsp_valid_i,
  output logic     mem_rsp_ready_o,
  input  mem_rsp_t mem_rsp_i
);

  localparam int unsigned ADDR_W     = PLEN;
  localparam int unsigned LINE_BYTES = 64;
  localparam int unsigned WAYS       = 2;
  localparam int unsigned WORDS      = LINE_BYTES / (XLEN / 8);
  localparam int unsigned SETS       = SIZE_BYTES / (LINE_BYTES * WAYS);
  localparam int unsigned BYTE_W     = $clog2(XLEN / 8);
  localparam int unsigned WORD_W     = $clog2(WORDS);
  localparam int unsigned OFFSET_W   = $clog2(LINE_BYTES);
  localparam int unsigned INDEX_W    = $clog2(SETS);
  localparam int unsigned TAG_W      = ADDR_W - INDEX_W - OFFSET_W;
  localparam int unsigned TAG_SRAM_W = ((TAG_W + 7) / 8) * 8;   // the SRAM writes whole bytes

  typedef enum logic [2:0] {S_IDLE, S_LOOKUP, S_WB_READ, S_WB_SEND, S_REFILL, S_RESPOND} state_e;
  state_e state_q, state_d;

  mem_req_t req_q, req_d;
  logic [TAG_W-1:0]   req_tag;
  logic [INDEX_W-1:0] req_idx;
  logic [WORD_W-1:0]  req_word;
  assign req_tag  = req_q.addr[ADDR_W-1 -: TAG_W];
  assign req_idx  = req_q.addr[OFFSET_W +: INDEX_W];
  assign req_word = req_q.addr[BYTE_W +: WORD_W];

  // Valid, dirty and LRU are flops because the SRAM is never reset.
  logic [WAYS-1:0][SETS-1:0] valid_q, valid_d, dirty_q, dirty_d;
  logic [SETS-1:0]           lru_q, lru_d;   // the way to replace next

  logic              victim_q, victim_d;
  logic [WORD_W-1:0] beat_q, beat_d;
  logic              sent_q, sent_d;         // beat request taken, waiting for its response
  logic [XLEN-1:0]   rdata_q, rdata_d;
  logic              err_q, err_d;
  logic [1:0]        errcode_q, errcode_d;

  logic [WAYS-1:0]                 tag_req, tag_we, data_req, data_we;
  logic [INDEX_W-1:0]              tag_addr;
  logic [INDEX_W+WORD_W-1:0]       data_addr;
  logic [XLEN/8-1:0]               data_be;
  logic [XLEN-1:0]                 data_wdata;
  logic [WAYS-1:0][TAG_SRAM_W-1:0] tag_rdata;
  logic [WAYS-1:0][XLEN-1:0]       data_rdata;

  for (genvar w = 0; w < WAYS; w++) begin : g_way
    meds_s1_sram #(.DW(TAG_SRAM_W), .DEPTH(SETS)) u_tag (
      .clk_i   (clk_i),
      .rst_ni  (rst_ni),
      .req_i   (tag_req[w]),
      .we_i    (tag_we[w]),
      .addr_i  (tag_addr),
      .be_i    ('1),
      .wdata_i (TAG_SRAM_W'(req_tag)),
      .rdata_o (tag_rdata[w])
    );
    meds_s1_sram #(.DW(XLEN), .DEPTH(SETS * WORDS)) u_data (
      .clk_i   (clk_i),
      .rst_ni  (rst_ni),
      .req_i   (data_req[w]),
      .we_i    (data_we[w]),
      .addr_i  (data_addr),
      .be_i    (data_be),
      .wdata_i (data_wdata),
      .rdata_o (data_rdata[w])
    );
  end

  logic [WAYS-1:0] way_hit;
  logic            hit, hit_way;
  for (genvar w = 0; w < WAYS; w++) begin : g_hit
    assign way_hit[w] = valid_q[w][req_idx] && (tag_rdata[w] == TAG_SRAM_W'(req_tag));
  end
  assign hit     = |way_hit;
  assign hit_way = way_hit[1];

  logic victim, victim_dirty;
  always_comb begin
    if      (!valid_q[0][req_idx]) victim = 1'b0;
    else if (!valid_q[1][req_idx]) victim = 1'b1;
    else                           victim = lru_q[req_idx];
  end
  assign victim_dirty = valid_q[victim][req_idx] && dirty_q[victim][req_idx];

  // A store hit does not take the next request: the single-port data SRAM is writing that cycle.
  assign lsu_req_ready_o = (state_q == S_IDLE) ||
                           (state_q == S_LOOKUP && hit && !req_q.we && lsu_rsp_ready_i);

  logic accept;
  assign accept = lsu_req_valid_i && lsu_req_ready_o;

  assign tag_addr  = accept ? lsu_req_i.addr[OFFSET_W +: INDEX_W] : req_idx;
  assign data_addr = accept ? lsu_req_i.addr[BYTE_W +: INDEX_W + WORD_W]
                            : {req_idx, ((state_q == S_LOOKUP) ? req_word : beat_q)};

  assign mem_rsp_ready_o = 1'b1;   // one request at a time, so its response is always wanted

  always_comb begin
    state_d   = state_q;
    req_d     = req_q;
    valid_d   = valid_q;
    dirty_d   = dirty_q;
    lru_d     = lru_q;
    victim_d  = victim_q;
    beat_d    = beat_q;
    sent_d    = sent_q;
    rdata_d   = rdata_q;
    err_d     = err_q;
    errcode_d = errcode_q;

    lsu_rsp_valid_o = 1'b0;
    lsu_rsp_o       = '0;
    lsu_rsp_o.id    = req_q.id;

    mem_req_valid_o = 1'b0;
    mem_req_o       = '0;
    mem_req_o.be    = '1;
    mem_req_o.size  = 3'($clog2(XLEN / 8));
    mem_req_o.mode  = PRIV_M;   // the core already checked the access that caused this line move

    tag_req    = '0;
    tag_we     = '0;
    data_req   = '0;
    data_we    = '0;
    data_be    = '1;
    data_wdata = mem_rsp_i.rdata;

    if (accept) begin
      req_d    = lsu_req_i;
      tag_req  = '1;
      data_req = '1;
    end

    unique case (state_q)
      S_IDLE: if (accept) state_d = S_LOOKUP;

      S_LOOKUP: begin
        if (hit) begin
          lsu_rsp_valid_o = 1'b1;
          lsu_rsp_o.rdata = data_rdata[hit_way];
          // Nothing changes until the response is taken, so a stalled response stays stable.
          if (lsu_rsp_ready_i) begin
            lru_d[req_idx] = !hit_way;
            if (req_q.we) begin
              data_req[hit_way]         = 1'b1;
              data_we[hit_way]          = 1'b1;
              data_be                   = req_q.be;
              data_wdata                = req_q.wdata;
              dirty_d[hit_way][req_idx] = 1'b1;
            end
            state_d = accept ? S_LOOKUP : S_IDLE;
          end else begin
            // SRAM read data is valid for one cycle only, so a stalled hit reads again.
            tag_req  = '1;
            data_req = '1;
          end
        end else begin
          victim_d = victim;
          beat_d   = '0;
          sent_d   = 1'b0;
          err_d    = 1'b0;
          state_d  = victim_dirty ? S_WB_READ : S_REFILL;
        end
      end

      S_WB_READ: begin
        tag_req[victim_q]  = 1'b1;
        data_req[victim_q] = 1'b1;
        state_d            = S_WB_SEND;
      end

      S_WB_SEND: begin
        // Read again until memory takes the beat; SRAM read data is valid for one cycle only.
        tag_req[victim_q]  = !sent_q;
        data_req[victim_q] = !sent_q;
        mem_req_valid_o = !sent_q;
        mem_req_o.we    = 1'b1;
        mem_req_o.addr  = XLEN'({tag_rdata[victim_q][TAG_W-1:0], req_idx, beat_q, {BYTE_W{1'b0}}});
        mem_req_o.wdata = data_rdata[victim_q];
        if (mem_req_valid_o && mem_req_ready_i) sent_d = 1'b1;
        // A write-back error is dropped: no instruction is waiting for that line any more.
        if (sent_q && mem_rsp_valid_i) begin
          sent_d  = 1'b0;
          beat_d  = beat_q + 1'b1;
          state_d = (beat_q == WORD_W'(WORDS - 1)) ? S_REFILL : S_WB_READ;
        end
      end

      S_REFILL: begin
        mem_req_valid_o = !sent_q;
        mem_req_o.addr  = XLEN'({req_tag, req_idx, beat_q, {BYTE_W{1'b0}}});
        if (mem_req_valid_o && mem_req_ready_i) sent_d = 1'b1;
        if (sent_q && mem_rsp_valid_i) begin
          sent_d             = 1'b0;
          beat_d             = beat_q + 1'b1;
          data_req[victim_q] = 1'b1;
          data_we[victim_q]  = 1'b1;
          // Answer from the refill beat, with the store merged in, so the set is not read again.
          if (beat_q == req_word) begin
            rdata_d = mem_rsp_i.rdata;
            if (req_q.we) begin
              for (int unsigned b = 0; b < XLEN / 8; b++) begin
                if (req_q.be[b]) data_wdata[b*8 +: 8] = req_q.wdata[b*8 +: 8];
              end
            end
          end
          if (mem_rsp_i.err) begin
            err_d     = 1'b1;
            errcode_d = mem_rsp_i.errcode;
          end
          if (beat_q == WORD_W'(WORDS - 1)) begin
            tag_req[victim_q]          = 1'b1;
            tag_we[victim_q]           = 1'b1;
            valid_d[victim_q][req_idx] = !err_d;
            dirty_d[victim_q][req_idx] = req_q.we && !err_d;
            lru_d[req_idx]             = !victim_q;
            state_d                    = S_RESPOND;
          end
        end
      end

      S_RESPOND: begin
        lsu_rsp_valid_o   = 1'b1;
        lsu_rsp_o.rdata   = rdata_q;
        lsu_rsp_o.err     = err_q;
        lsu_rsp_o.errcode = errcode_q;
        if (lsu_rsp_ready_i) state_d = S_IDLE;
      end

      default: state_d = S_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q   <= S_IDLE;
      req_q     <= '0;
      valid_q   <= '0;
      dirty_q   <= '0;
      lru_q     <= '0;
      victim_q  <= 1'b0;
      beat_q    <= '0;
      sent_q    <= 1'b0;
      rdata_q   <= '0;
      err_q     <= 1'b0;
      errcode_q <= '0;
    end else begin
      state_q   <= state_d;
      req_q     <= req_d;
      valid_q   <= valid_d;
      dirty_q   <= dirty_d;
      lru_q     <= lru_d;
      victim_q  <= victim_d;
      beat_q    <= beat_d;
      sent_q    <= sent_d;
      rdata_q   <= rdata_d;
      err_q     <= err_d;
      errcode_q <= errcode_d;
    end
  end

  // A cacheable access needs no size, mode or byte offset, the upper address bits are above PLEN,
  // and with one request outstanding the response id is not needed.
  logic unused_ok;
  assign unused_ok = ^{req_q.addr[XLEN-1:ADDR_W], req_q.addr[BYTE_W-1:0], req_q.size,
                       req_q.mode, mem_rsp_i.id};

endmodule
