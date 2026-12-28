// The four floppy drives' track data (clk = 14.318 MHz). In place of upstream's four WOZ controllers (a file parser and 32 KB of block RAM each) the APPLICATION
// takes the image apart: it lays every track down as a bit stream in the DDR2 and writes a table; this module serves the bytes under the head and stores what the
// machine writes. Drives: 0 = 5.25" #1 (slot 6), 1 = 5.25" #2, 2 = 3.5" #1 (slot 5), 3 = 3.5" #2.
//
// DDR2, drive d at SLOT_LINE + d * 4 MB (line numbers of 16 bytes in the core's region):
//   + 0x000000  the tracks, 16 KB apart at most as the table says (first bit = bit 7 of byte 0)
//   + 0x3F0000  the table, one 16 byte line per track id: [31:0] bits in the track (0 = nothing recorded there), [63:32] the track's first line within the slot
//   track id: 5.25" = the WOZ TMAP index (quarter track 0..159), 3.5" = {cylinder[6:0], side}
// The table line of a drive is read when its head has moved (or the disk was changed). Track bytes come through two 16 byte line buffers (LUT RAM) for the drive the IWM looks at
// (`sel`): the line under the head and the one behind it, so a byte is always there one clock after its address, as the drive model expects of a block RAM.
// Machine writes: the byte goes into the line buffer and, masked, to the DDR2; the track's bit in the dirty map is set. The application reads the map byte by byte:
// a toggle on dq_tgl reads byte dq_idx = {drive, id[7:3]} and clears it in the same clock (gs_regs.v), so no write is lost between the two; wr_seq counts per drive.
`timescale 1ns / 1ps
module gs_trk #(
    parameter [21:0] SLOT_LINE = 22'h100000                // byte 0x1000000 of the region = DDR2 0x02000000
) (
    input  wire         clk, rst,
    input  wire [3:0]   mounted,                            // clk; low for at least 4 clocks at a disk change
    input  wire [1:0]   sel,
    input  wire [31:0]  id4,                                // {id3, id2, id1, id0}
    input  wire [63:0]  addr4,                              // byte address under each head
    output reg  [67:0]  count4 = 68'd0,                     // 17 bits each
    output wire [3:0]   valid4,
    output reg  [3:0]   loaded4 = 4'd0,                     // one clock: the head has a new track
    output reg  [7:0]   data = 8'd0,
    input  wire [3:0]   we4,
    input  wire [63:0]  waddr4,
    input  wire [31:0]  wdata4,
    // dirty map
    input  wire         dq_tgl,                             // synchronous to clk
    input  wire [6:0]   dq_idx,
    output reg  [7:0]   dq_byte = 8'd0,
    output reg          dq_done = 1'b0,
    output reg  [15:0]  wr_seq = 16'd0,
    output wire         busy,
    // auxiliary DDR2 port
    output reg          x_req = 1'b0, x_we = 1'b0,
    output reg  [21:0]  x_line = 22'd0,
    output reg  [3:0]   x_ix = 4'd0,                        // write: one byte at x_ix
    output reg  [7:0]   x_byte = 8'd0,
    input  wire         x_done,
    input  wire         b_v,                                // read: the line's bytes, 0 .. 15
    input  wire [3:0]   b_ix,
    input  wire [7:0]   b
);
    // ------------------------------------------------------------------ per drive: the track its table line is loaded for
    reg [7:0]  cur [0:3];
    reg [3:0]  cv = 4'd0;
    (* ram_style = "distributed" *) reg [17:0] base [0:3];  // first line within the slot (4 MB / 16)
    wire [7:0] id [0:3];
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : d
        assign id[g] = id4[8 * g +: 8];
        assign valid4[g] = cv[g] & (cur[g] == id[g]) & mounted[g];
    end endgenerate
    integer i;
    initial for (i = 0; i < 4; i = i + 1) begin cur[i] = 8'd0; base[i] = 18'd0; end

    localparam J_NONE = 2'd0, J_TAB = 2'd1, J_WR = 2'd2, J_LINE = 2'd3;
    reg [1:0]  job = J_NONE;
    reg        jb = 1'b0;                                   // which buffer a line job fills

    // ------------------------------------------------------------------ the selected drive's byte
    wire [15:0] ra = addr4[16 * sel +: 16];
    wire [16:0] cnt = count4[17 * sel +: 17];
    // a track has at most 1024 lines
    wire [9:0]  lcur = ra[13:4];
    wire [9:0]  llast = cnt[16:7] - ((cnt[6:0] == 7'd0) ? 10'd1 : 10'd0);              // line of the last bit
    wire [9:0]  lnext = (lcur >= llast) ? 10'd0 : lcur + 10'd1;
    (* ram_style = "distributed" *) reg [7:0] lb [0:31];    // the two line buffers: {buffer, byte}
    reg [9:0]   ln0 = 10'd0, ln1 = 10'd0;
    reg         v0 = 1'b0, v1 = 1'b0;
    reg [1:0]   lsel = 2'd0; reg [7:0] lid = 8'd0;          // the drive and track they belong to
    wire        same = (lsel == sel) & (lid == cur[sel]);
    wire        h0 = v0 & same & (ln0 == lcur), h1 = v1 & same & (ln1 == lcur);
    wire        n0 = v0 & same & (ln0 == lnext), n1 = v1 & same & (ln1 == lnext);
    wire [7:0]  lq = lb[{h1, ra[3:0]}];
    always @(posedge clk) data <= (h0 | h1) ? lq : 8'h00;

    // ------------------------------------------------------------------ machine writes: a queue of four bytes
    reg [29:0] wq [0:3];                                    // {drive, byte address, data} + id is taken from cur
    reg [2:0]  wqw = 3'd0, wqr = 3'd0;
    wire       wq_empty = wqw == wqr;
    wire [1:0] wd_s = we4[0] ? 2'd0 : we4[1] ? 2'd1 : we4[2] ? 2'd2 : 2'd3;
    wire       wd_any = |(we4 & valid4 & {|count4[67:51], |count4[50:34], |count4[33:17], |count4[16:0]});    // nothing is recorded where the table has no track
    wire [15:0] wa = waddr4[16 * wd_s +: 16];
    wire [7:0]  wb = wdata4[8 * wd_s +: 8];
    wire [29:0] wh = wq[wqr[1:0]];
    // the bits of a byte come one by one, each with the whole byte: while the last one still waits (and is not the one under way) the new one takes its place
    wire [2:0]  wqt = wqw - 3'd1;
    wire [2:0]  wqn = wqw - wqr;
    wire        wq_same = (wqn >= 3'd2) & (wq[wqt[1:0]][25:8] == {wd_s, wa});
    // the buffers' one write port: a machine write to a line that is held, else a line that comes in
    wire       wh0 = v0 & (ln0 == wa[13:4]), wh1 = v1 & (ln1 == wa[13:4]);
    wire       lw_m = wd_any & (wd_s == lsel) & (wh0 | wh1);
    // a line that comes in takes its 16 clocks without a gap; a machine write waits for them (writes are 28 clocks apart or more, and the line that comes in is another one)
    reg        lp = 1'b0; reg [4:0] lpa = 5'd0; reg [7:0] lpd = 8'd0;
    wire       lin = b_v & (job == J_LINE);
    always @(posedge clk) begin
        if (lw_m) begin lp <= 1'b1; lpa <= {wh1, wa[3:0]}; lpd <= wb; end
        else if (!lin) lp <= 1'b0;
    end
    always @(posedge clk) if (lin | lp) lb[lin ? {jb, b_ix} : lpa] <= lin ? b : lpd;
    reg        turn = 1'b0;
    wire       need_next = valid4[sel] && cnt != 17'd0 && (h0 | h1) && !(n0 | n1);
    wire       wr_go = !wq_empty && !(turn && need_next);
    wire [17:0] base_q = base[wr_go ? wh[25:24] : sel];
    // the dirty map: 128 bytes of LUT RAM, bit = track id
    (* ram_style = "distributed" *) reg [7:0] dm [0:127];
    integer i1;
    initial for (i1 = 0; i1 < 128; i1 = i1 + 1) dm[i1] = 8'h00;
    reg        dq_d = 1'b0;
    wire       dq_ev = dq_tgl != dq_d;
    wire       dw = wd_any;                                 // a write goes first, the application's read waits a clock
    wire [6:0] dma = dw ? {wd_s, cur[wd_s][7:3]} : dq_idx;
    wire [7:0] dmq = dm[dma];
    always @(posedge clk) begin
        if (dw) dm[dma] <= dmq | (8'h01 << cur[wd_s][2:0]);
        else if (dq_ev) begin dm[dma] <= 8'h00; dq_byte <= dmq; dq_d <= dq_tgl; dq_done <= ~dq_done; end
        if (dw) begin
            wq[wq_same ? wqt[1:0] : wqw[1:0]] <= {4'd0, wd_s, wa, wb};
            if (!wq_same) wqw <= wqw + 3'd1;
            wr_seq[4 * wd_s +: 4] <= wr_seq[4 * wd_s +: 4] + 4'd1;
        end
    end

    // ------------------------------------------------------------------ the jobs: table, writes, the line under the head, the line behind it
    reg [1:0]  jd = 2'd0;
    reg [7:0]  jid = 8'd0;
    reg [9:0]  jl = 10'd0;
    reg        jbad = 1'b0;                                 // a byte of this very line was written while it was on its way: read it again. Only then: at 28 clocks a bit
                                                            // (3.5") a write always falls into the line behind the head's way in, which must not cost that line
    wire       jhit = wd_any & (wd_s == jd) & (wa[13:4] == jl);
    reg [1:0]  scan = 2'd0;
    reg [34:0] tl = 35'd0;                                  // the table line that comes in
    wire [3:0] need_tab;
    generate for (g = 0; g < 4; g = g + 1) begin : n
        assign need_tab[g] = mounted[g] & ~(cv[g] & cur[g] == id[g]);
    end endgenerate
    wire [21:0] slot_s = SLOT_LINE + {2'b00, scan, 18'd0};
    wire [21:0] slot_l = SLOT_LINE + {2'b00, sel, 18'd0};
    wire [21:0] slot_w = SLOT_LINE + {2'b00, wh[25:24], 18'd0};
    assign busy = (job != J_NONE) | ~wq_empty;
    always @(posedge clk) begin
        loaded4 <= 4'd0;
        scan <= scan + 2'd1;
        for (i = 0; i < 4; i = i + 1) if (!mounted[i]) begin cv[i] <= 1'b0; count4[17 * i +: 17] <= 17'd0; end
        if (rst) begin cv <= 4'd0; v0 <= 1'b0; v1 <= 1'b0; end
        if (jhit && job == J_LINE) jbad <= 1'b1;
        if (b_v && job == J_TAB) begin                      // {bits, first line}, little endian
            if (b_ix == 4'd0) tl[7:0] <= b;
            if (b_ix == 4'd1) tl[15:8] <= b;
            if (b_ix == 4'd2) tl[16] <= b[0];
            if (b_ix == 4'd4) tl[24:17] <= b;
            if (b_ix == 4'd5) tl[32:25] <= b;
            if (b_ix == 4'd6) tl[34:33] <= b[1:0];
        end
        case (job)
        J_NONE:
            if (wr_go) begin    // writes first: a track change must not overtake them (base belongs to cur). After each, the line behind the head's may go
                                                            // (nothing that waits is written there): bits that never stop must not keep it out
                job <= J_WR; x_req <= 1'b1; x_we <= 1'b1;
                x_line <= slot_w + {4'd0, base_q} + {12'd0, wh[21:12]};
                x_ix <= wh[11:8]; x_byte <= wh[7:0];
            end else if (need_tab[scan] && !wd_any && wq_empty) begin
                job <= J_TAB; jd <= scan; jid <= id[scan]; x_req <= 1'b1; x_we <= 1'b0; cv[scan] <= 1'b0;
                x_line <= slot_s + 22'h03F000 + {14'd0, id[scan]};
            end else if (valid4[sel] && cnt != 17'd0 && !(h0 | h1)) begin
                // the buffer that does not hold the next line takes the current one
                job <= J_LINE; jl <= lcur; jd <= sel; jid <= cur[sel]; jb <= n0; jbad <= wd_any & (wa[13:4] == lcur); if (n0) v1 <= 1'b0; else v0 <= 1'b0; x_req <= 1'b1; x_we <= 1'b0;
                x_line <= slot_l + {4'd0, base_q} + {12'd0, lcur};
            end else if (need_next) begin
                job <= J_LINE; turn <= 1'b0; jl <= lnext; jd <= sel; jid <= cur[sel]; jb <= h0; jbad <= wd_any & (wa[13:4] == lnext); if (h0) v1 <= 1'b0; else v0 <= 1'b0; x_req <= 1'b1; x_we <= 1'b0;
                x_line <= slot_l + {4'd0, base_q} + {12'd0, lnext};
            end
        J_WR: if (x_done) begin x_req <= 1'b0; turn <= 1'b1; wqr <= wqr + 3'd1; job <= J_NONE; end
        J_TAB: if (x_done) begin
            x_req <= 1'b0; job <= J_NONE;
            if (mounted[jd] && !rst) begin
                cur[jd] <= jid; cv[jd] <= 1'b1; count4[17 * jd +: 17] <= tl[16:0]; base[jd] <= tl[34:17];
                loaded4[jd] <= 1'b1;
                if (lsel == jd) begin v0 <= 1'b0; v1 <= 1'b0; end
            end
        end
        default: if (x_done) begin
            x_req <= 1'b0; job <= J_NONE;
            if (valid4[jd] && cur[jd] == jid && !rst && !jbad && !jhit) begin
                if (lsel != jd || lid != jid) begin v0 <= 1'b0; v1 <= 1'b0; end
                lsel <= jd; lid <= jid;
                if (jb) begin ln1 <= jl; v1 <= 1'b1; end
                else    begin ln0 <= jl; v0 <= 1'b1; end
            end
        end
        endcase
    end
endmodule
