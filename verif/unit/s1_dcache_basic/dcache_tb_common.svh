// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// Shared by the s1_dcache_basic tests. Each test includes it in its own module, so every test
// gets a fresh cache.

  logic clk, rst_n;
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  // Address fields use the same formulas as the cache (2 ways, 64-byte lines), so the tests
  // still hold if SIZE_BYTES changes (R-V2).
  localparam int unsigned SIZE_BYTES = 8192;
  localparam int unsigned WORDS      = 64 / (XLEN / 8);
  localparam int unsigned BYTE_W     = $clog2(XLEN / 8);
  localparam int unsigned WORD_W     = $clog2(WORDS);
  localparam int unsigned OFFSET_W   = $clog2(64);
  localparam int unsigned INDEX_W    = $clog2(SIZE_BYTES / (64 * 2));
  localparam int unsigned TAG_W      = PLEN - INDEX_W - OFFSET_W;

  logic     lsu_req_valid, lsu_req_ready, lsu_rsp_valid, lsu_rsp_ready;
  mem_req_t lsu_req;
  mem_rsp_t lsu_rsp;
  logic     mem_req_valid, mem_req_ready, mem_rsp_valid, mem_rsp_ready;
  mem_req_t mem_req;
  mem_rsp_t mem_rsp;

  s1_dcache_basic #(.SIZE_BYTES(SIZE_BYTES)) dut (
    .clk_i           (clk),
    .rst_ni          (rst_n),
    .lsu_req_valid_i (lsu_req_valid),
    .lsu_req_ready_o (lsu_req_ready),
    .lsu_req_i       (lsu_req),
    .lsu_rsp_valid_o (lsu_rsp_valid),
    .lsu_rsp_ready_i (lsu_rsp_ready),
    .lsu_rsp_o       (lsu_rsp),
    .mem_req_valid_o (mem_req_valid),
    .mem_req_ready_i (mem_req_ready),
    .mem_req_o       (mem_req),
    .mem_rsp_valid_i (mem_rsp_valid),
    .mem_rsp_ready_o (mem_rsp_ready),
    .mem_rsp_i       (mem_rsp)
  );

  task automatic check(input string name, input logic [XLEN-1:0] got, input logic [XLEN-1:0] exp);
    checks++;
    if (got !== exp) begin
      errors++;
      $display("  FAIL %-40s got=0x%0h exp=0x%0h", name, got, exp);
    end
  endtask

  function automatic logic [XLEN-1:0] addr_of(input int unsigned tag, input int unsigned set,
                                              input int unsigned word);
    return XLEN'({TAG_W'(tag), INDEX_W'(set), WORD_W'(word), BYTE_W'(0)});
  endfunction

  function automatic logic [XLEN-1:0] line_of(input logic [XLEN-1:0] a);
    return {a[XLEN-1:OFFSET_W], OFFSET_W'(0)};
  endfunction

  function automatic logic [XLEN-1:0] word_of(input logic [XLEN-1:0] a);
    return {a[XLEN-1:BYTE_W], BYTE_W'(0)};
  endfunction

  // A word nobody wrote holds its own address, so a wrong word shows at once. ready comes only
  // after a request has waited a cycle, so a cache whose valid waits for ready hangs (R-C10).
  logic [XLEN-1:0] mem_words [logic [XLEN-1:0]];
  logic            err_lines [logic [XLEN-1:0]];

  function automatic logic [XLEN-1:0] mem_read(input logic [XLEN-1:0] a);
    if (mem_words.exists(word_of(a))) return mem_words[word_of(a)];
    return word_of(a);
  endfunction

  int unsigned     refills = 0, writebacks = 0, protocol_errors = 0;
  int unsigned     line_seq = 0, refill_seq = 0, wb_seq = 0, rd_beat = 0, wr_beat = 0;
  logic [XLEN-1:0] refill_addr, wb_addr;
  logic [XLEN-1:0] wb_data [WORDS];

  initial begin
    logic        taken, waiting;
    mem_req_t    held, last;
    taken         = 1'b0;
    waiting       = 1'b0;
    mem_req_ready = 1'b0;
    mem_rsp_valid = 1'b0;
    mem_rsp       = '0;
    forever begin
      @(negedge clk);
      #1;
      mem_rsp_valid = taken;
      mem_rsp       = '0;
      if (taken) begin
        mem_rsp.id = last.id;
        if (!last.we) begin
          mem_rsp.rdata = mem_read(last.addr);
          if (err_lines.exists(line_of(last.addr))) begin
            mem_rsp.err     = 1'b1;
            mem_rsp.errcode = 2'b01;
          end
        end
      end

      if (rst_n && !mem_rsp_ready) protocol_errors++;
      if (waiting && (!mem_req_valid || mem_req != held)) protocol_errors++;   // R-C10

      mem_req_ready = waiting;
      taken   = rst_n && mem_req_valid && mem_req_ready;
      waiting = rst_n && mem_req_valid && !mem_req_ready;
      held    = mem_req;

      if (taken) begin
        if (mem_rsp_valid) protocol_errors++;   // one request at a time
        if (mem_req.size != 3'd3 || mem_req.be != '1 || mem_req.mode != PRIV_M) protocol_errors++;
        last = mem_req;
        if (mem_req.we) begin
          if (mem_req.addr[BYTE_W +: WORD_W] != WORD_W'(wr_beat)) protocol_errors++;
          if (wr_beat % WORDS == 0) begin
            writebacks++;
            wb_addr = line_of(mem_req.addr);
            wb_seq  = ++line_seq;
          end else if (line_of(mem_req.addr) != wb_addr) begin
            protocol_errors++;
          end
          wb_data[mem_req.addr[BYTE_W +: WORD_W]] = mem_req.wdata;
          mem_words[word_of(mem_req.addr)]        = mem_req.wdata;
          wr_beat++;
        end else begin
          if (mem_req.addr[BYTE_W +: WORD_W] != WORD_W'(rd_beat)) protocol_errors++;
          if (rd_beat % WORDS == 0) begin
            refills++;
            refill_addr = line_of(mem_req.addr);
            refill_seq  = ++line_seq;
          end else if (line_of(mem_req.addr) != refill_addr) begin
            protocol_errors++;
          end
          rd_beat++;
        end
      end
    end
  end

  logic [XLEN-1:0] shadow [logic [XLEN-1:0]];

  function automatic logic [XLEN-1:0] expected(input logic [XLEN-1:0] a);
    if (shadow.exists(word_of(a))) return shadow[word_of(a)];
    return word_of(a);
  endfunction

  function automatic logic [XLEN-1:0] merge(input logic [XLEN-1:0] old_w,
                                            input logic [XLEN-1:0] new_w,
                                            input logic [7:0]      be);
    logic [XLEN-1:0] m;
    for (int unsigned b = 0; b < 8; b++) m[b*8 +: 8] = be[b] ? new_w[b*8 +: 8] : old_w[b*8 +: 8];
    return m;
  endfunction

  int unsigned n_access = 0;
  logic [1:0]  last_errcode;

  task automatic reset();
    lsu_req_valid = 1'b0;
    lsu_req       = '0;
    lsu_rsp_ready = 1'b1;
    rst_n         = 1'b0;
    repeat (3) @(negedge clk);
    rst_n         = 1'b1;
  endtask

  // Every second response is held back a cycle to test back-pressure. ok: the id came back, a
  // held response did not change, and valid dropped after the handshake.
  task automatic access(input logic we, input logic [XLEN-1:0] a, input logic [7:0] be,
                        input logic [XLEN-1:0] wdata, output logic [XLEN-1:0] rdata,
                        output logic err, output int unsigned lat, output logic ok);
    int unsigned stall;
    logic [3:0]  id;
    stall = n_access % 2;
    id    = 4'(n_access);
    n_access++;

    @(negedge clk);
    lsu_req       = '0;
    lsu_req.addr  = a;
    lsu_req.we    = we;
    lsu_req.be    = be;
    lsu_req.wdata = wdata;
    lsu_req.size  = 3'd3;
    lsu_req.mode  = PRIV_M;
    lsu_req.id    = id;
    lsu_req_valid = 1'b1;
    lsu_rsp_ready = (stall == 0);
    #1;
    while (!lsu_req_ready) begin
      @(negedge clk);
      #1;
    end
    @(negedge clk);
    lsu_req_valid = 1'b0;
    #1;
    lat = 1;
    while (!lsu_rsp_valid) begin
      @(negedge clk);
      #1;
      lat++;
    end
    rdata = lsu_rsp.rdata;
    err   = lsu_rsp.err;
    last_errcode = lsu_rsp.errcode;
    ok    = (lsu_rsp.id == id);
    repeat (stall) begin
      @(negedge clk);
      #1;
      ok &= lsu_rsp_valid && (lsu_rsp.rdata == rdata) && (lsu_rsp.err == err);
    end
    lsu_rsp_ready = 1'b1;
    @(negedge clk);
    #1;
    ok &= !lsu_rsp_valid;
  endtask

  localparam int unsigned HIT         = 0;   // no line fetched
  localparam int unsigned MISS        = 1;   // one line fetched
  localparam int unsigned NO_WB       = 0;
  localparam int unsigned WB          = 1;
  localparam int unsigned HIT_LATENCY = 1;

  task automatic traffic_check(input string name, input logic [XLEN-1:0] a,
                               input int unsigned r0, input int unsigned w0,
                               input int unsigned exp_refills, input int unsigned exp_wbs);
    check({name, ": refills"},     XLEN'(refills - r0),    XLEN'(exp_refills));
    check({name, ": write-backs"}, XLEN'(writebacks - w0), XLEN'(exp_wbs));
    if (exp_refills == MISS) check({name, ": refill address"}, refill_addr, line_of(a));
    if (exp_refills == MISS && exp_wbs == WB) begin
      check({name, ": write-back before refill"}, XLEN'(wb_seq < refill_seq), XLEN'(1));
    end
  endtask

  task automatic load_check(input string name, input logic [XLEN-1:0] a,
                            input int unsigned exp_refills, input int unsigned exp_wbs = NO_WB);
    logic [XLEN-1:0] d;
    logic            e, ok;
    int unsigned     r0, w0, lat;
    r0 = refills;
    w0 = writebacks;
    access(1'b0, a, 8'hFF, '0, d, e, lat, ok);
    check({name, ": data"},      d,         expected(a));
    check({name, ": err"},       XLEN'(e),  XLEN'(0));
    check({name, ": handshake"}, XLEN'(ok), XLEN'(1));
    traffic_check(name, a, r0, w0, exp_refills, exp_wbs);
    if (exp_refills == HIT) check({name, ": latency"}, XLEN'(lat), XLEN'(HIT_LATENCY));
  endtask

  // A store's data is checked by the loads after it.
  task automatic store_check(input string name, input logic [XLEN-1:0] a, input logic [7:0] be,
                             input logic [XLEN-1:0] wdata, input int unsigned exp_refills,
                             input int unsigned exp_wbs = NO_WB);
    logic [XLEN-1:0] d;
    logic            e, ok;
    int unsigned     r0, w0, lat;
    r0 = refills;
    w0 = writebacks;
    access(1'b1, a, be, wdata, d, e, lat, ok);
    shadow[word_of(a)] = merge(expected(a), wdata, be);
    check({name, ": err"},       XLEN'(e),  XLEN'(0));
    check({name, ": handshake"}, XLEN'(ok), XLEN'(1));
    traffic_check(name, a, r0, w0, exp_refills, exp_wbs);
    if (exp_refills == HIT) check({name, ": latency"}, XLEN'(lat), XLEN'(HIT_LATENCY));
  endtask

  task automatic wb_check(input string name, input logic [XLEN-1:0] line_addr);
    check({name, ": write-back address"}, wb_addr, line_addr);
    for (int unsigned i = 0; i < WORDS; i++) begin
      check($sformatf("%s: write-back word %0d", name, i), wb_data[i],
            expected(line_addr + XLEN'(i * 8)));
    end
  endtask

  // n hits with valid kept high take n + 1 cycles, because the first request is taken in IDLE.
  // With stall set, rsp_ready toggles and a held response must not change.
  task automatic hit_stream_check(input string name, input logic [XLEN-1:0] base,
                                  input int unsigned n, input bit stall = 1'b0);
    int unsigned     sent, got, cycles;
    logic            take_req, take_rsp, held;
    logic [XLEN-1:0] held_data;
    sent   = 0;
    got    = 0;
    cycles = 0;
    held   = 1'b0;
    @(negedge clk);
    lsu_req       = '0;
    lsu_req.addr  = base;
    lsu_req.be    = 8'hFF;
    lsu_req.size  = 3'd3;
    lsu_req.mode  = PRIV_M;
    lsu_req_valid = 1'b1;
    lsu_rsp_ready = 1'b1;
    while (got < n) begin
      #1;
      if (held) check({name, ": held response"}, XLEN'(lsu_rsp_valid && lsu_rsp.rdata == held_data),
                      XLEN'(1));
      take_req  = lsu_req_valid && lsu_req_ready;
      take_rsp  = lsu_rsp_valid && lsu_rsp_ready;
      held      = lsu_rsp_valid && !lsu_rsp_ready;
      held_data = lsu_rsp.rdata;
      if (take_rsp) begin
        check($sformatf("%s %0d: data", name, got), lsu_rsp.rdata, expected(base + XLEN'(8 * got)));
        got++;
      end
      @(negedge clk);
      cycles++;
      if (stall) lsu_rsp_ready = !lsu_rsp_ready;
      if (take_req) begin
        sent++;
        if (sent < n) lsu_req.addr = base + XLEN'(8 * sent);
        else          lsu_req_valid = 1'b0;
      end
    end
    lsu_rsp_ready = 1'b1;
    if (!stall) check({name, ": cycles"}, XLEN'(cycles), XLEN'(n + 1));
  endtask

  task automatic finish_test();
    check("memory protocol errors", XLEN'(protocol_errors), XLEN'(0));
    done = 1'b1;
  endtask
