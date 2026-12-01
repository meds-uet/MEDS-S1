// uart_regs_axil.sv
// AXI4-Lite slave + register block.
//
// Register map (word offsets). RDATA 0x10 and WDATA 0x14 come from the datapath
// diagram; the other offsets are a placeholder map, adjust to the WP9 spec.
//
//   0x00 CTRL       RW  [0]      PARITY_EN (even parity)
//                       [31:16]  NCO divisor, baud = clk / (16 * (NCO + 1))
//   0x04 STATUS     RO  [0] TX_EMPTY  [1] TX_FULL  [2] RX_EMPTY  [3] RX_FULL  [4] TX_BUSY
//   0x08 ERR        W1C [0] PARITY_ERR  [1] FRAME_ERR  [2] OVERRUN_ERR   (sticky)
//   0x0C FIFO_LVL   RO  [3:0] TX level   [11:8] RX level
//   0x10 RDATA      RO  [7:0] oldest RX byte, the read pops the RX FIFO
//   0x14 WDATA      WO  [7:0] byte to send, pushed into the TX FIFO
//   0x18, 0x1C      reserved (read 0, writes ignored)
//
// Change CTRL only while the link is idle (STATUS.TX_BUSY = 0, no frame in RX).
// A write to WDATA while TX_FULL is dropped.
//
// AXI notes: one outstanding write and one outstanding read, always OKAY.
// AWREADY/WREADY wait for both AWVALID and WVALID, which the spec allows.

module uart_regs_axil #(
    parameter int ADDR_W  = 8,
    parameter int FIFO_AW = 3
) (
    input  logic                clk,
    input  logic                rst,          // active high

    // ---------------- AXI4-Lite slave ----------------
    input  logic [ADDR_W-1:0]   s_axi_awaddr,
    input  logic                s_axi_awvalid,
    output logic                s_axi_awready,

    input  logic [31:0]         s_axi_wdata,
    input  logic [3:0]          s_axi_wstrb,
    input  logic                s_axi_wvalid,
    output logic                s_axi_wready,

    output logic [1:0]          s_axi_bresp,
    output logic                s_axi_bvalid,
    input  logic                s_axi_bready,

    input  logic [ADDR_W-1:0]   s_axi_araddr,
    input  logic                s_axi_arvalid,
    output logic                s_axi_arready,

    output logic [31:0]         s_axi_rdata,
    output logic [1:0]          s_axi_rresp,
    output logic                s_axi_rvalid,
    input  logic                s_axi_rready,

    // ---------------- to the UART core ----------------
    output logic                parity_en,
    output logic                ctrl_we,
    output logic [15:0]         ctrl_ncox,
    input  logic [15:0]         divisor_rd,

    output logic [7:0]          reg_wdata,
    output logic                push_tx,

    output logic                pop_rx,
    input  logic [7:0]          rx_rdata,

    input  logic                tx_empty,
    input  logic                tx_full,
    input  logic                rx_empty,
    input  logic                rx_full,
    input  logic                tx_busy,
    input  logic [FIFO_AW:0]    tx_count,
    input  logic [FIFO_AW:0]    rx_count,

    input  logic                parity_err_p,
    input  logic                frame_err_p,
    input  logic                overrun_err_p
);

    localparam logic [2:0] R_CTRL   = 3'd0;
    localparam logic [2:0] R_STATUS = 3'd1;
    localparam logic [2:0] R_ERR    = 3'd2;
    localparam logic [2:0] R_LVL    = 3'd3;
    localparam logic [2:0] R_RDATA  = 3'd4;
    localparam logic [2:0] R_WDATA  = 3'd5;

    // =====================================================================
    //  write channel
    // =====================================================================
    logic       wr_go;
    logic [2:0] wr_idx;

    assign wr_go         = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;
    assign s_axi_bresp   = 2'b00;
    assign wr_idx        = s_axi_awaddr[4:2];

    always_ff @(posedge clk) begin
        if (rst)                    s_axi_bvalid <= 1'b0;
        else if (wr_go)             s_axi_bvalid <= 1'b1;
        else if (s_axi_bready)      s_axi_bvalid <= 1'b0;
    end

    logic hit_ctrl, hit_err, hit_wdata;

    assign hit_ctrl  = wr_go && (wr_idx == R_CTRL);
    assign hit_err   = wr_go && (wr_idx == R_ERR);
    assign hit_wdata = wr_go && (wr_idx == R_WDATA) && s_axi_wstrb[0];

    // CTRL: PARITY_EN lives here, the NCO field lives in DIVISOR_REG (baud gen)
    always_ff @(posedge clk) begin
        if (rst)                                  parity_en <= 1'b0;
        else if (hit_ctrl && s_axi_wstrb[0])      parity_en <= s_axi_wdata[0];
    end

    assign ctrl_we   = hit_ctrl && (s_axi_wstrb[2] || s_axi_wstrb[3]);
    assign ctrl_ncox = { s_axi_wstrb[3] ? s_axi_wdata[31:24] : divisor_rd[15:8],
                         s_axi_wstrb[2] ? s_axi_wdata[23:16] : divisor_rd[7:0] };

    // WDATA: bus data goes to WDATA_REG every clock (in the datapath), the
    // push comes one clock later.
    assign reg_wdata = s_axi_wdata[7:0];

    always_ff @(posedge clk) begin
        if (rst) push_tx <= 1'b0;
        else     push_tx <= hit_wdata && !tx_full;
    end

    // ERR: sticky flags, write 1 to clear, a new event wins over a clear
    logic [2:0] err_q;

    always_ff @(posedge clk) begin
        if (rst) begin
            err_q <= 3'b000;
        end else begin
            if (hit_err && s_axi_wstrb[0]) err_q <= err_q & ~s_axi_wdata[2:0];
            if (parity_err_p)  err_q[0] <= 1'b1;
            if (frame_err_p)   err_q[1] <= 1'b1;
            if (overrun_err_p) err_q[2] <= 1'b1;
        end
    end

    // =====================================================================
    //  read channel
    // =====================================================================
    logic       rd_go;
    logic [2:0] rd_idx;
    logic [31:0] rd_mux;

    assign rd_go         = s_axi_arvalid && !s_axi_rvalid;
    assign s_axi_arready = rd_go;
    assign s_axi_rresp   = 2'b00;
    assign rd_idx        = s_axi_araddr[4:2];

    // reading RDATA pops the RX FIFO in the same clock the data is captured
    assign pop_rx = rd_go && (rd_idx == R_RDATA) && !rx_empty;

    always_comb begin
        rd_mux = 32'd0;
        case (rd_idx)
            R_CTRL:   rd_mux = {divisor_rd, 15'd0, parity_en};
            R_STATUS: rd_mux = {27'd0, tx_busy, rx_full, rx_empty, tx_full, tx_empty};
            R_ERR:    rd_mux = {29'd0, err_q};
            R_LVL: begin
                rd_mux[FIFO_AW:0]     = tx_count;
                rd_mux[8+FIFO_AW:8]   = rx_count;
            end
            R_RDATA:  rd_mux = rx_empty ? 32'd0 : {24'd0, rx_rdata};
            default:  rd_mux = 32'd0;
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= 32'd0;
        end else if (rd_go) begin
            s_axi_rvalid <= 1'b1;
            s_axi_rdata  <= rd_mux;
        end else if (s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end

endmodule
