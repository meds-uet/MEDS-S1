// uart_top.sv
// UART with AXI4-Lite register interface (MEDS-S1 WP9).
//
//   AXI4-Lite -> uart_regs_axil -> uart_tx_ctrl / uart_tx_datapath -> tx_o
//                                  uart_rx_ctrl / uart_rx_datapath <- rx_i
//                                  uart_baud_gen (shared by TX and RX)

module uart_top #(
    parameter int CLK_HZ  = 100_000_000,   // default divisor is computed from these two
    parameter int BAUD    = 115_200,
    parameter int ADDR_W  = 8
) (
    input  logic                clk,
    input  logic                aresetn,   // AXI reset, active low

    // AXI4-Lite slave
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

    // serial pins
    input  logic                rx_i,
    output logic                tx_o
);

    localparam int FIFO_AW = 3;            // 8-entry FIFOs

    logic rst;
    assign rst = ~aresetn;

    // ---------------- register block <-> core ----------------
    logic                parity_en;
    logic                ctrl_we;
    logic [15:0]         ctrl_ncox, divisor_rd;
    logic [7:0]          reg_wdata, rx_rdata;
    logic                push_tx, pop_rx;
    logic                tx_empty, tx_full, rx_empty, rx_full, tx_busy;
    logic [FIFO_AW:0]    tx_count, rx_count;
    logic                parity_err_p, frame_err_p, overrun_err_p;

    // ---------------- baud ----------------
    logic tick_16x, baud_tick;

    // ---------------- TX controller <-> datapath ----------------
    logic pop_tx, load_data_reg, tx_frame_load, tx_shift_en, tx_line_en;

    // ---------------- RX controller <-> datapath ----------------
    logic rx_sync, sample_en, bit_done, byte_done, parity_ok, stop_ok;
    logic rx_active, rx_shift_en, bit_cnt_en, bit_cnt_clr;
    logic rx_par_cap, rx_stop_cap, rx_data_ld, rx_fifo_wr;

    uart_regs_axil #(.ADDR_W(ADDR_W), .FIFO_AW(FIFO_AW)) u_regs (
        .clk            (clk),
        .rst            (rst),
        .s_axi_awaddr   (s_axi_awaddr),
        .s_axi_awvalid  (s_axi_awvalid),
        .s_axi_awready  (s_axi_awready),
        .s_axi_wdata    (s_axi_wdata),
        .s_axi_wstrb    (s_axi_wstrb),
        .s_axi_wvalid   (s_axi_wvalid),
        .s_axi_wready   (s_axi_wready),
        .s_axi_bresp    (s_axi_bresp),
        .s_axi_bvalid   (s_axi_bvalid),
        .s_axi_bready   (s_axi_bready),
        .s_axi_araddr   (s_axi_araddr),
        .s_axi_arvalid  (s_axi_arvalid),
        .s_axi_arready  (s_axi_arready),
        .s_axi_rdata    (s_axi_rdata),
        .s_axi_rresp    (s_axi_rresp),
        .s_axi_rvalid   (s_axi_rvalid),
        .s_axi_rready   (s_axi_rready),
        .parity_en      (parity_en),
        .ctrl_we        (ctrl_we),
        .ctrl_ncox      (ctrl_ncox),
        .divisor_rd     (divisor_rd),
        .reg_wdata      (reg_wdata),
        .push_tx        (push_tx),
        .pop_rx         (pop_rx),
        .rx_rdata       (rx_rdata),
        .tx_empty       (tx_empty),
        .tx_full        (tx_full),
        .rx_empty       (rx_empty),
        .rx_full        (rx_full),
        .tx_busy        (tx_busy),
        .tx_count       (tx_count),
        .rx_count       (rx_count),
        .parity_err_p   (parity_err_p),
        .frame_err_p    (frame_err_p),
        .overrun_err_p  (overrun_err_p)
    );

    uart_baud_gen #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_baud (
        .clk        (clk),
        .rst        (rst),
        .ctrl_we    (ctrl_we),
        .ctrl_ncox  (ctrl_ncox),
        .divisor_rd (divisor_rd),
        .tick_16x   (tick_16x),
        .baud_tick  (baud_tick)
    );

    // ---------------- TX ----------------
    uart_tx_ctrl u_tx_ctrl (
        .clk            (clk),
        .rst            (rst),
        .parity_en      (parity_en),
        .baud_tick      (baud_tick),
        .tx_fifo_empty  (tx_empty),
        .pop_tx         (pop_tx),
        .load_data_reg  (load_data_reg),
        .tx_frame_load  (tx_frame_load),
        .tx_shift_en    (tx_shift_en),
        .tx_line_en     (tx_line_en),
        .tx_busy        (tx_busy)
    );

    uart_tx_datapath #(.FIFO_AW(FIFO_AW)) u_tx_dp (
        .clk            (clk),
        .rst            (rst),
        .parity_en      (parity_en),
        .reg_wdata      (reg_wdata),
        .push_tx        (push_tx),
        .pop_tx         (pop_tx),
        .load_data_reg  (load_data_reg),
        .tx_frame_load  (tx_frame_load),
        .tx_shift_en    (tx_shift_en),
        .tx_line_en     (tx_line_en),
        .tx_fifo_empty  (tx_empty),
        .tx_fifo_full   (tx_full),
        .tx_fifo_count  (tx_count),
        .tx_o           (tx_o)
    );

    // ---------------- RX ----------------
    uart_rx_ctrl u_rx_ctrl (
        .clk            (clk),
        .rst            (rst),
        .parity_en      (parity_en),
        .rx_sync        (rx_sync),
        .sample_en      (sample_en),
        .bit_done       (bit_done),
        .byte_done      (byte_done),
        .parity_ok      (parity_ok),
        .stop_ok        (stop_ok),
        .rx_fifo_full   (rx_full),
        .rx_active      (rx_active),
        .rx_shift_en    (rx_shift_en),
        .bit_cnt_en     (bit_cnt_en),
        .bit_cnt_clr    (bit_cnt_clr),
        .rx_par_cap     (rx_par_cap),
        .rx_stop_cap    (rx_stop_cap),
        .rx_data_ld     (rx_data_ld),
        .rx_fifo_wr     (rx_fifo_wr),
        .parity_err_p   (parity_err_p),
        .frame_err_p    (frame_err_p),
        .overrun_err_p  (overrun_err_p)
    );

    uart_rx_datapath #(.FIFO_AW(FIFO_AW)) u_rx_dp (
        .clk            (clk),
        .rst            (rst),
        .rx_i           (rx_i),
        .tick_16x       (tick_16x),
        .parity_en      (parity_en),
        .rx_active      (rx_active),
        .rx_shift_en    (rx_shift_en),
        .bit_cnt_en     (bit_cnt_en),
        .bit_cnt_clr    (bit_cnt_clr),
        .rx_par_cap     (rx_par_cap),
        .rx_stop_cap    (rx_stop_cap),
        .rx_data_ld     (rx_data_ld),
        .rx_fifo_wr     (rx_fifo_wr),
        .rx_sync        (rx_sync),
        .sample_en      (sample_en),
        .bit_done       (bit_done),
        .byte_done      (byte_done),
        .parity_ok      (parity_ok),
        .stop_ok        (stop_ok),
        .rx_fifo_full   (rx_full),
        .pop_rx         (pop_rx),
        .rx_rdata       (rx_rdata),
        .rx_fifo_empty  (rx_empty),
        .rx_fifo_count  (rx_count)
    );

endmodule
