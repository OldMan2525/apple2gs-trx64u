// The auxiliary DDR2 port of the Apple IIgs core (job 3 of gs_ddr.v) shared by two clients, clk domain: the floppy tracks (gs_trk.v, first) and the hard disk's sectors
// (gs_hdd.v). One 16 byte shift register serves both, so neither has a line of its own: the clients see bytes.
//   read:                a job's line comes as 16 bytes on `b` with b_v, number b_ix, one a clock (t_sel / h_sel: whose), then the client's done
//   write, hard disk:    b_ix asks for byte 0 .. 15 (b_ask); h_byte answers two clocks later
//   write, floppy:       one byte, t_byte, at t_ix
// A client holds req with line / we / byte until its one-clock done.
`timescale 1ns / 1ps
module gs_aux (
    input  wire         clk, clk28,
    input  wire         t_req, t_we,
    input  wire [21:0]  t_line,
    input  wire [3:0]   t_ix,
    input  wire [7:0]   t_byte,
    output reg          t_done = 1'b0,
    output wire         t_v,
    input  wire         h_req, h_we,
    input  wire [21:0]  h_line,
    input  wire [7:0]   h_byte,
    output reg          h_done = 1'b0,
    output wire         h_v,
    output wire [3:0]   b_ix,
    output wire [7:0]   b,
    output reg          x_tgl = 1'b0,
    output reg  [21:0]  x_line = 22'd0,
    output reg          x_we = 1'b0,
    output reg  [15:0]  x_wmask = 16'hFFFF,
    output wire [127:0] x_wdata,
    input  wire         x_done,
    input  wire [127:0] x_rdata
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] s = 2'b00;
    always @(posedge clk28) s <= {s[0], x_done};
    localparam IDLE = 2'd0, GET = 2'd1, WAIT = 2'd2, OUT = 2'd3;
    reg [1:0]   st = IDLE;
    reg         d = 1'b0, who = 1'b0;
    reg [4:0]   n = 5'd0;
    reg [127:0] sh = 128'd0;
    assign x_wdata = sh;
    assign b = sh[7:0];
    assign b_ix = n[3:0];
    assign t_v = st == OUT & ~who;
    assign h_v = st == OUT & who;
    always @(posedge clk) begin
        t_done <= 1'b0; h_done <= 1'b0;
        case (st)
        IDLE: begin
            n <= 5'd0;
            if (t_req && !t_done) begin
                who <= 1'b0; x_line <= t_line; x_we <= t_we; x_wmask <= ~(16'h0001 << t_ix); x_tgl <= ~x_tgl; st <= WAIT;
                if (t_we) sh <= {16{t_byte}};
            end else if (h_req && !h_done) begin
                who <= 1'b1; x_line <= h_line; x_we <= h_we; x_wmask <= 16'h0000;
                if (h_we) st <= GET; else begin x_tgl <= ~x_tgl; st <= WAIT; end
            end
        end
        GET: begin                                          // byte n asked for, its value two clocks behind
            n <= n + 5'd1;
            if (n >= 5'd2) sh <= {h_byte, sh[127:8]};
            if (n == 5'd17) begin n <= 5'd0; x_tgl <= ~x_tgl; st <= WAIT; end
        end
        WAIT: if (s[1] != d) begin
            d <= ~d;
            if (x_we) begin st <= IDLE; if (who) h_done <= 1'b1; else t_done <= 1'b1; end
            else begin sh <= x_rdata; n <= 5'd0; st <= OUT; end
        end
        OUT: begin
            sh <= {8'd0, sh[127:8]}; n <= n + 5'd1;
            if (n == 5'd15) begin n <= 5'd0; st <= IDLE; if (who) h_done <= 1'b1; else t_done <= 1'b1; end
        end
        endcase
    end
endmodule
