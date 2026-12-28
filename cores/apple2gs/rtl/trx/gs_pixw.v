// The VGC's picture -> a frame buffer in the DDR2 for the host's pixel layer (circuit of cores/x16/rtl/trx/x16_pixw.v: line buffer, toggle to ui_clk, one MIG write
// per 128 bit word on the host's e_ port). RGB565, 704 x 240, 1408 bytes a row, four buffers FB_STRIDE apart:
//   32 pixels of border, 640 pixels of picture, 32 pixels of border;  240 lines: all an NTSC frame shows, the middle of a PAL one.
// The VGC draws everything at 14.318 MHz: Super Hi-Res as 640 dots at x = 52..691 of its 744 dot line, the Apple II modes as 560 dots at x = 92..651. On a real IIgs
// both fill the same width, so an Apple II line is resampled 7 : 8 here (each output dot a blend of its two neighbours, weights in eighths). With `exact` the 560 dots go
// out one to one, centred, with 72 dots of border: sharper 80 column text, a narrower picture.
// clk = 28.636 MHz with one dot per `ce` (every second clock), so the one extra dot in eight fits in between. The machine's picture never stops (reset or pause included).
`timescale 1ns / 1ps
module gs_pixw #(
    parameter [26:0] FB_BASE_W   = 27'h0C80000,        // 16-bit units: byte 0x01900000 >> 1
    parameter [26:0] FB_STRIDE_W = 27'h0080000         // byte 0x00100000 >> 1
) (
    input  wire         clk, ce,
    input  wire [23:0]  rgb,
    input  wire         hb, vb,
    input  wire         shr,                           // NEWVIDEO b7
    input  wire         exact,
    output wire         quiet,
    output reg  [7:0]   latest = 8'd0,                 // b7 valid, b1:0 buffer of the newest complete picture
    output reg  [7:0]   seq = 8'd0,
    output reg  [15:0]  overruns = 16'd0,
    input  wire         ui_clk, ui_rst,
    output reg  [26:0]  e_addr = 27'd0,
    output reg  [2:0]   e_cmd = 3'd0,
    output reg          e_en = 1'b0,
    input  wire         e_rdy,
    output reg  [127:0] e_wdf_data = 128'd0,
    output wire [15:0]  e_wdf_mask,
    output wire         e_wdf_wren
);
    localparam integer WORDS = 88;
    localparam [7:0]   ROWS = 8'd240;
    // ------------------------------------------------------------------ the dot stream -> 704 dots a line
    reg        hb_d = 1'b1, vb_d = 1'b1;
    reg [9:0]  x = 10'd0;                               // dot of the visible line
    reg [8:0]  vline = 9'd0, vtotal = 9'd240;           // visible line, and how many the last frame had (PAL: 290)
    wire       pal = vtotal > 9'd260;
    wire [8:0] row9 = pal ? vline - 9'd25 : vline;
    wire       row_ok = row9 < {1'b0, ROWS};
    reg        wide = 1'b0;                             // this line is resampled
    reg [23:0] px = 24'd0, pp = 24'd0;                  // this dot and the one before it
    reg        d_v = 1'b0, d_first = 1'b0;              // a dot arrived (one clock after ce)
    reg [9:0]  dx = 10'd0;
    always @(posedge clk) begin
        d_v <= 1'b0; d_first <= 1'b0;
        if (ce) begin
            hb_d <= hb; vb_d <= vb;
            if (!vb && vb_d) vline <= 9'd0;
            else if (hb && !hb_d && !vb) vline <= vline + 9'd1;
            if (vb && !vb_d) vtotal <= vline;
            x <= hb ? 10'd0 : x + 10'd1;
            if (!hb && !vb) begin
                px <= rgb; pp <= px; dx <= x; d_v <= 1'b1; d_first <= x == 10'd0;
                if (x < 10'd16) wide <= ~shr & ~exact;
            end
        end
    end
    // resampling: output j = 0..639 lies at input position j * 7 / 8. Dot i of the 560 completes output floor(8 i / 7) (weights below), dot 7 k completes two.
    //   phase p = i mod 7:  out = (a * wa + b * (8 - wa)) / 8 with a = dot i - 1, b = dot i
    //   p = 0: output 8k, all b, then nothing;  p = 1..6: output 8k + p, a * p / 8 + b * (8 - p) / 8;  p = 0 of the next seven also makes output 8k + 7: a * 7 / 8 + b / 8
    reg [2:0]  p = 3'd0;
    reg        second = 1'b0;                           // the extra dot, one clock later
    wire       in560 = (dx >= 10'd92) & (dx < 10'd652);
    wire       in_w  = (dx >= 10'd60) & (dx < 10'd684);
    wire       in_n  = (dx >= 10'd20) & (dx < 10'd724);
    // the dot at x = 652 only finishes output 639
    wire       tail = dx == 10'd652;
    function [7:0] mixc(input [7:0] a, input [7:0] b, input [2:0] wa);
        reg [10:0] m;
        begin m = a * wa + b * (4'd8 - {1'b0, wa}) + 11'd4; mixc = m[10:3]; end
    endfunction
    function [23:0] mix(input [23:0] a, input [23:0] b, input [2:0] wa);
        mix = {mixc(a[23:16], b[23:16], wa), mixc(a[15:8], b[15:8], wa), mixc(a[7:0], b[7:0], wa)};
    endfunction
    reg        o_v = 1'b0; reg [23:0] o = 24'd0; reg o_first = 1'b0;
    always @(posedge clk) begin
        o_v <= 1'b0; o_first <= 1'b0; second <= 1'b0;
        if (d_v) begin
            if (!wide) begin o_v <= in_n; o <= px; o_first <= dx == 10'd20; end
            else if (in560) begin
                p <= (p == 3'd6) ? 3'd0 : p + 3'd1;
                o_v <= 1'b1;
                if (p == 3'd0 && dx != 10'd92) begin o <= mix(pp, px, 3'd7); second <= 1'b1; end
                else o <= mix(pp, px, p);
            end else if (tail) begin o_v <= 1'b1; o <= pp; second <= 1'b1; end
            else begin p <= 3'd0; o_v <= in_w; o <= px; o_first <= dx == 10'd60; end
        end else if (second) begin o_v <= 1'b1; o <= px; end
    end

    // ------------------------------------------------------------------ dots -> words -> lines
    wire [15:0] pix = {o[23:19], o[15:10], o[7:3]};
    reg [127:0] acc = 128'd0;
    reg [2:0]   pk = 3'd0;
    reg [6:0]   grp = 7'd0;
    reg         half = 1'b0;
    reg         on = 1'b0;                              // the line is one of the 240
    reg [7:0]   row = 8'd0;
    reg [1:0]   fwb = 2'd0;
    (* ram_style = "block" *) reg [127:0] lb [0:255];
    reg         ln_tgl = 1'b0;
    reg [7:0]   ln_row = 8'd0;
    reg [1:0]   ln_wb = 2'd0;
    reg         ln_half = 1'b0;
    reg         waiting_last = 1'b0;
    wire        ack_tgl;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ack_s = 2'b00;
    assign quiet = ack_s[1] == ln_tgl;
    wire        on_n  = o_first ? row_ok : on;
    wire [2:0]  pk_b  = o_first ? 3'd0 : pk;
    wire [6:0]  grp_b = o_first ? 7'd0 : grp;
    wire [7:0]  row_n = o_first ? row9[7:0] : row;
    wire        put = o_v & on_n & (grp_b != WORDS);
    wire        word_done = put & (pk_b == 3'd7);
    wire [127:0] word = {pix, acc[127:16]};
    always @(posedge clk) begin
        ack_s <= {ack_s[0], ack_tgl};
        if (o_first) begin on <= row_ok; row <= row9[7:0]; if (row_ok && row9 == 9'd0) begin fwb <= fwb + 2'd1; waiting_last <= 1'b0; end end
        if (put) begin acc <= word; pk <= pk_b + 3'd1; grp <= grp_b + {6'd0, word_done}; end
        if (word_done) lb[{half, grp_b}] <= word;
        if (word_done && grp_b == WORDS - 1) begin
            if (!quiet) overruns <= overruns + 16'd1;
            ln_tgl <= ~ln_tgl; ln_row <= row_n; ln_wb <= fwb; ln_half <= half; half <= ~half;
            if (row_n == ROWS - 8'd1) waiting_last <= 1'b1;
        end
        if (waiting_last && quiet) begin waiting_last <= 1'b0; latest <= {1'b1, 5'd0, fwb}; seq <= seq + 8'd1; end
    end

    // ------------------------------------------------------------------ ui_clk side
    (* ASYNC_REG = "TRUE" *) reg [2:0] ln_s = 3'b000;
    reg         ack_r = 1'b0;
    assign ack_tgl = ack_r;
    reg [127:0] lb_q = 128'd0;
    reg [7:0]   rd_a = 8'd0;
    reg [2:0]   us = 3'd0;
    reg [6:0]   ug = 7'd0;
    reg [7:0]   u_row = 8'd0;
    reg [1:0]   u_wb = 2'd0;
    reg         u_half = 1'b0;
    reg [26:0]  buf_w = 27'd0;
    localparam U_IDLE = 3'd0, U_BASE = 3'd1, U_RD = 3'd2, U_W1 = 3'd3, U_W2 = 3'd4, U_PUT = 3'd5, U_NEXT = 3'd6;
    // row * 704 = row * (512 + 128 + 64)
    wire [26:0] row_w = {10'd0, u_row, 9'd0} + {12'd0, u_row, 7'd0} + {13'd0, u_row, 6'd0};
    assign e_wdf_mask = 16'h0000;
    assign e_wdf_wren = e_en & (e_cmd == 3'b000);
    always @(posedge ui_clk) lb_q <= lb[rd_a];
    always @(posedge ui_clk) begin
        ln_s <= {ln_s[1:0], ln_tgl};
        if (ui_rst) begin us <= U_IDLE; e_en <= 1'b0; ack_r <= ln_s[2]; end
        else case (us)
        U_IDLE: if (ln_s[2] != ack_r) begin u_row <= ln_row; u_wb <= ln_wb; u_half <= ln_half; ug <= 7'd0; us <= U_BASE; end
        U_BASE: begin
            buf_w <= FB_BASE_W + (u_wb[0] ? FB_STRIDE_W : 27'd0) + (u_wb[1] ? {FB_STRIDE_W[25:0], 1'b0} : 27'd0) + row_w;
            us <= U_RD;
        end
        U_RD: begin rd_a <= {u_half, ug}; us <= U_W1; end
        U_W1: us <= U_W2;
        U_W2: begin e_wdf_data <= lb_q; e_addr <= buf_w + {17'd0, ug, 3'd0}; e_cmd <= 3'b000; e_en <= 1'b1; us <= U_PUT; end
        U_PUT: if (e_rdy) begin e_en <= 1'b0; us <= U_NEXT; end
        U_NEXT: if (ug == WORDS - 1) begin ack_r <= ln_s[2]; us <= U_IDLE; end else begin ug <= ug + 7'd1; us <= U_RD; end
        default: us <= U_IDLE;
        endcase
    end
endmodule
