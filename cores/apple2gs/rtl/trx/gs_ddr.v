// The DDR2 side of the Apple IIgs core on the host's real-time port c_* (ui_clk; a command is taken when `en && rdy`, a write offers command, data and byte
// mask (1 = not written) at once, read data comes back in order). BASE_W = 16-bit word address of the region (byte 0x01000000). Three jobs, in this order:
//   1. the CPU's write queue (gs_mem.v): bytes that follow each other within one 16 byte line become one write
//   2. line fetches of the CPU's cache: one line, or a line and its neighbour back to back
//   3. the auxiliary port: one line read, or written with a byte mask, for the floppy tracks and the hard disk's sectors (gs_aux.v), 22 bit line number (64 MB)
// A fetch starts only when the queue is empty and its last bytes have been handed to the controller: reads never pass the CPU's writes.
// Data buses towards clk (f_data1, f_data2, x_rdata) are stable from before their done toggle until the next request of that kind.
`timescale 1ns / 1ps
module gs_ddr #(
    parameter [26:0] BASE_W = 27'h0800000
) (
    input  wire         ui_clk, ui_rst,
    input  wire [31:0]  wq_q,
    input  wire         wq_empty,
    output wire         wq_pop,
    input  wire         f_tgl,
    input  wire [19:0]  f_line,
    input  wire         f_first,
    output reg          f_done1 = 1'b0, f_done2 = 1'b0,
    output reg  [127:0] f_data1 = 128'd0, f_data2 = 128'd0,
    input  wire         x_tgl,
    input  wire [21:0]  x_line,
    input  wire         x_we,
    input  wire [15:0]  x_wmask,                // 1 = byte not written
    input  wire [127:0] x_wdata,
    output reg          x_done = 1'b0,
    output reg  [127:0] x_rdata = 128'd0,
    output reg  [26:0]  c_addr = 27'd0,
    output reg  [2:0]   c_cmd = 3'b001,
    output reg          c_en = 1'b0,
    input  wire         c_rdy,
    output reg  [127:0] c_wdf_data = 128'd0,
    output reg  [15:0]  c_wdf_mask = 16'hFFFF,
    output wire         c_wdf_wren,
    input  wire [127:0] c_rd_data,
    input  wire         c_rd_valid
);
    assign c_wdf_wren = c_en & (c_cmd == 3'b000);
    (* ASYNC_REG = "TRUE" *) reg [2:0] fs = 3'b000, xs = 3'b000;
    reg f_pend = 1'b0, x_pend = 1'b0;
    // the write being put together
    reg         w_v = 1'b0;
    reg [19:0]  w_line = 20'd0;
    reg [127:0] w_d = 128'd0;
    reg [15:0]  w_m = 16'hFFFF;
    wire        same = wq_q[31:12] == w_line;
    localparam IDLE = 3'd0, WISS = 3'd1, FISS1 = 3'd2, FISS2 = 3'd3, FWAIT = 3'd4, XISS = 3'd5, XWAIT = 3'd6;
    reg [2:0] st = IDLE;
    reg [1:0] got = 2'd0;
    reg       first = 1'b0;
    // bytes go into w_* while nothing else is on: at IDLE, and while an earlier write is being offered
    assign wq_pop = ~ui_rst & ~wq_empty & (st == IDLE) & (~w_v | same);
    integer i;
    wire [26:0] fa  = BASE_W + {4'd0, f_line, 3'b000};
    wire [26:0] fa2 = fa + 27'd8;
    always @(posedge ui_clk) begin
        fs <= {fs[1:0], f_tgl}; xs <= {xs[1:0], x_tgl};
        if (fs[2] != fs[1]) f_pend <= 1'b1;
        if (xs[2] != xs[1]) x_pend <= 1'b1;
        if (wq_pop) begin
            w_v <= 1'b1; w_line <= wq_q[31:12];
            for (i = 0; i < 16; i = i + 1) if (wq_q[11:8] == i[3:0]) w_d[8 * i +: 8] <= wq_q[7:0];
            w_m <= (w_v ? w_m : 16'hFFFF) & ~(16'h0001 << wq_q[11:8]);
        end
        if (ui_rst) begin
            // the controller starts again: ask again for whatever was open (no read data of before will come)
            if (st == WISS) w_v <= 1'b1;
            if (st == FISS1 || st == FISS2 || st == FWAIT) f_pend <= 1'b1;
            if (st == XISS || st == XWAIT) x_pend <= 1'b1;
            st <= IDLE; c_en <= 1'b0;
        end else case (st)
        IDLE:
            if (w_v && (wq_empty || !same)) begin
                c_addr <= BASE_W + {4'd0, w_line, 3'b000}; c_cmd <= 3'b000; c_en <= 1'b1; c_wdf_data <= w_d; c_wdf_mask <= w_m; w_v <= 1'b0; st <= WISS;
            end else if (!w_v && wq_empty) begin
                if (f_pend) begin
                    f_pend <= 1'b0; first <= f_first; got <= 2'd0;
                    c_addr <= fa; c_cmd <= 3'b001; c_en <= 1'b1; c_wdf_mask <= 16'hFFFF; st <= f_first ? FISS1 : FISS2;
                end else if (x_pend) begin
                    x_pend <= 1'b0;
                    c_addr <= BASE_W + {2'd0, x_line, 3'b000}; c_cmd <= x_we ? 3'b000 : 3'b001; c_en <= 1'b1; c_wdf_data <= x_wdata;
                    c_wdf_mask <= x_we ? x_wmask : 16'hFFFF; st <= XISS;
                end
            end
        WISS: if (c_rdy) begin c_en <= 1'b0; st <= IDLE; end
        FISS1: if (c_rdy) begin c_addr <= fa2; st <= FISS2; end
        FISS2: if (c_rdy) begin c_en <= 1'b0; st <= FWAIT; end
        XISS: if (c_rdy) begin
            c_en <= 1'b0;
            if (c_cmd == 3'b000) begin x_done <= ~x_done; st <= IDLE; end else st <= XWAIT;
        end
        XWAIT: if (c_rd_valid) begin x_rdata <= c_rd_data; x_done <= ~x_done; st <= IDLE; end
        default: ;
        endcase
        // read data of a fetch: may arrive while the second command is still being offered
        if (!ui_rst && c_rd_valid && (st == FISS1 || st == FISS2 || st == FWAIT)) begin
            if (first && got == 2'd0) begin f_data1 <= c_rd_data; f_done1 <= ~f_done1; got <= 2'd1; end
            else begin f_data2 <= c_rd_data; f_done2 <= ~f_done2; st <= IDLE; end
        end
    end
endmodule
