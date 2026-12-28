// Keyboard of the Apple IIgs core (clk = 14.318 MHz): the C64U's own keys and a USB keyboard -> PS/2 style events for upstream's adb.v (ps2_key: {toggle, down, code}).
//   C64 matrix: 64 keys, index col * 8 + row, 1 = down, plus three keys on pad buttons. Translated by the SYMBOL on the key cap: SHIFT + 2 types ", : types : ... where the
//   Apple keyboard makes a symbol with another SHIFT state than the C64, SHIFT is pressed / released around the key (sh_out) and put back when that key goes up.
//   Keys the C64 has no symbol for:  C= Open Apple / Command    F1 Option / Solid Apple    CTRL Control    RUN/STOP Esc    left arrow Tab    F3 Caps Lock
//   F7 Reset (with CTRL, as on the Apple)    F5 Clear / forward delete    CRSR keys arrows    up arrow ^    SHIFT up arrow ~    pound \    SHIFT pound |
//   SHIFT @ `    SHIFT : [    SHIFT ; ]    SHIFT + {    SHIFT * }    SHIFT - _
//   USB keyboard: the application's raw key events (HID usage in b6:0, modifiers 68-6F, b7 = up), as the keys are labelled: Alt = Open Apple, Windows / Cmd = Option.
// Everything goes through one queue, one event every 2 ms (adb.v takes one at a time). While the machine is held for the menu (`hold`) nothing is down, and a key
// that was held when the menu closed stays blocked until it is up (as cores/x16).
`timescale 1ns / 1ps
module gs_kbd (
    input  wire        clk, rst,
    input  wire        hold,
    input  wire [63:0] c64,
    input  wire [2:0]  padkeys,
    input  wire        raw_stb,
    input  wire [7:0]  raw,
    output wire        raw_room,                // at least 8 more events fit
    output reg  [10:0] ps2_key = 11'd0
);
`include "gs_kbd_tab.vh"
    localparam [66:0] MODS = (67'd1 << 15) | (67'd1 << 52) | (67'd1 << 58) | (67'd1 << 61) | (67'd1 << 4);
    // SHIFT LOCK glitch filter: the host's hotkey poll takes a locked SHIFT out of the matrix for a moment (cores/x16/rtl/trx/x16_top.v)
    reg [18:0] ls_cnt = 19'd0; reg ls = 1'b0;
    always @(posedge clk)
        if (c64[15]) begin ls <= 1'b1; ls_cnt <= 19'd0; end
        else if (ls) begin if (ls_cnt == 19'd286000) ls <= 1'b0; else ls_cnt <= ls_cnt + 19'd1; end
    wire [66:0] kin = {padkeys, c64[63:16], c64[15] | ls, c64[14:0]};
    reg  [66:0] blk = 67'd0;
    always @(posedge clk) if (hold) blk <= ~MODS; else blk <= blk & kin;
    wire [66:0] k = hold ? 67'd0 : (kin & ~blk);
    wire        shift = k[15] | k[52];

    // ------------------------------------------------------------------ the queue: {up, usage}
    reg [7:0]  q [0:63];
    reg [5:0]  qw = 6'd0, qr = 6'd0;
    wire [5:0] qn = qw - qr;
    assign raw_room = qn < 6'd48;
    reg        put = 1'b0; reg [7:0] pv = 8'd0;
    always @(posedge clk) if (put) begin q[qw] <= pv; qw <= qw + 6'd1; end

    // ------------------------------------------------------------------ scan: one key a clock, an event takes up to three clocks
    reg [66:0] was = 67'd0;
    reg [6:0]  s = 7'd0;
    reg [7:0]  dn [0:66];                       // what the key sent when it went down (its symbol does not change while it is held)
    reg        sh_out = 1'b0;                   // SHIFT as the Apple sees it from the C64's keys
    reg [6:0]  sh_key = 7'd127;                 // the key that has SHIFT bent (127: none)
    reg [1:0]  ph = 2'd0;
    reg [8:0]  u = 9'd0;
    reg        rq = 1'b0; reg [7:0] rv = 8'd0;  // one raw event waiting
    integer i;
    initial for (i = 0; i < 67; i = i + 1) dn[i] = 8'd0;
    wire       isshift = (s == 7'd15) | (s == 7'd52);
    wire       ch = k[s] != was[s];
    wire       want = u[8] ? shift : u[7];
    localparam [6:0] LSH = 7'h69;
    always @(posedge clk) begin
        put <= 1'b0;
        if (raw_stb) begin rq <= 1'b1; rv <= raw; end
        case (ph)
        2'd0: begin
            u <= c64_usage({shift, s});
            if (qn >= 6'd60) ;                                          // full: wait
            else if (sh_key == 7'd127 && sh_out != shift) begin put <= 1'b1; pv <= {~shift, LSH}; sh_out <= shift; end
            else if (rq && !put) begin put <= 1'b1; pv <= rv; rq <= raw_stb; end
            else if (ch && !isshift) ph <= 2'd1;
            else begin was[s] <= k[s]; s <= (s == 7'd66) ? 7'd0 : s + 7'd1; end
        end
        2'd1:
            if (!was[s]) begin                                          // down
                if (u[6:0] != 7'd0 && !(u[6:5] == 2'b11 && u[3]) && want != sh_out) begin put <= 1'b1; pv <= {~want, LSH}; sh_out <= want; end
                if (!u[8] && u[7] != shift) sh_key <= s;
                else if (u[6:0] != 7'd0 && !(u[6:5] == 2'b11 && u[3]) && sh_key != 7'd127) sh_key <= 7'd127;
                ph <= 2'd2;
            end else ph <= 2'd2;
        2'd2: begin
            if (!was[s]) begin put <= u[6:0] != 7'd0; pv <= {1'b0, u[6:0]}; dn[s] <= {1'b0, u[6:0]}; end
            else begin put <= dn[s][6:0] != 7'd0; pv <= {1'b1, dn[s][6:0]}; if (sh_key == s) sh_key <= 7'd127; end
            was[s] <= ~was[s]; ph <= 2'd3;
        end
        default: begin s <= (s == 7'd66) ? 7'd0 : s + 7'd1; ph <= 2'd0; end
        endcase
        if (rst) begin rq <= 1'b0; end
    end

    // ------------------------------------------------------------------ one event every 2 ms
    reg [14:0] t = 15'd0;
    reg [7:0]  e = 8'd0; reg ev = 1'b0;
    wire [8:0] code = hid_ps2(e[6:0]);
    always @(posedge clk) begin
        ev <= 1'b0;
        if (t != 15'd0) t <= t - 15'd1;
        else if (qw != qr && !put) begin e <= q[qr]; qr <= qr + 6'd1; ev <= 1'b1; t <= 15'd28636; end
        if (ev && code != 9'd0) ps2_key <= {~ps2_key[10], ~e[7], code};
    end
endmodule
