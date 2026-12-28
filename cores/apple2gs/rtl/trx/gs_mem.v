// The CPU's memory path of the Apple IIgs core: fast RAM (banks 00-7F), the ROM images and the part of E0/E1 the video never reads, all in the DDR2, behind
// ONE 16 KB direct-mapped write-through cache (1024 lines x 16 bytes) that answers within the CPU cycle, so the 65C816 can run at 14.318 MHz (one clk per cycle).
//
// How a hit fits into one clk (69.8 ns): the CPU's address comes out of its registers after posedge clk, the block RAMs are read at clk_n (the same clock,
// 180 degrees later) and tag compare + byte select run combinationally into the CPU's next posedge clk. Both halves are ordinary 34.9 ns paths for the timing
// analyser, no multicycle constraint. All writes into the block RAMs happen at posedge clk, never at the edge that reads.
//
// a = byte offset in the core's 16 MB DDR2 region (gs_top.v has the map). The CPU side:
//   rd / wr     level: this bus cycle reads / writes this memory          commit   the CPU (or the hard disk's DMA) ends its cycle at this edge if stall = 0
//   q           read data, valid while rd & ~stall                        stall    hold RDY: line not there yet, or the write queue is full
// Writes go into a 16 entry queue to the DDR2 (gs_ddr.v joins bytes of one line) and update the line if it is cached. A read miss asks for the line AND the next
// one; the second waits in gs_ddr's f_data2 as a stream buffer (sb_*): code that runs straight ahead finds its next line there and only the line after it is fetched.
// A fetch is served after every queued write (gs_ddr), so a line never comes back older than the CPU's own writes; a write to the line in the stream buffer drops it.
// refresh_skip: a real IIgs loses 5 of 50 ticks to DRAM refresh; here misses cost time instead, so the refresh cycles of clock_divider.v are left out as long as
// misses have already taken that much (credit counter). flush (level): forget everything (reset; the application writes the DDR2 directly while the machine is held).
`timescale 1ns / 1ps
module gs_mem (
    input  wire         clk,            // 14.318 MHz
    input  wire         clk_n,          // the same, 180 degrees
    input  wire         clk28,          // 28.636 MHz, edge aligned (synchroniser stages only)
    input  wire         flush,
    input  wire [23:0]  a,
    input  wire         rd, wr, commit,
    input  wire [7:0]   wd,
    output wire [7:0]   q,
    output wire         stall,
    output reg          refresh_skip = 1'b0,
    output wire         idle,           // nothing queued or in flight
    // the write queue, read side in ui_clk
    input  wire         ui_clk,
    output wire [31:0]  wq_q,           // {offset[23:0], data}
    output wire         wq_empty,
    input  wire         wq_pop,
    // line fetches (gs_ddr.v)
    output reg          f_tgl = 1'b0,
    output reg  [19:0]  f_line = 20'd0,
    output reg          f_first = 1'b0, // 1: f_line into f_data1 and f_line + 1 into f_data2; 0: f_line into f_data2 only
    input  wire         f_done1, f_done2,
    input  wire [127:0] f_data1, f_data2,
    output reg  [31:0]  n_miss = 32'd0
);
    // ------------------------------------------------------------------ storage: four words + the tags
    wire [9:0] idx = a[13:4];
    reg         fw = 1'b0;                              // this edge installs a line
    wire        inst;
    wire [127:0] inst_d;
    wire         hit;
    wire         cw = commit & wr & ~stall & hit;       // this edge updates one byte
    // One write enable per 32 bit word, no byte enables: Vivado 2024.1 built the form with byte enables so that single byte writes were lost (board and netlist, 2026-12-27; whole
    // lines were fine). A byte write puts back the word this very cycle has read at clk_n (hit is true, so it is the word of this address) with one byte replaced.
    wire [127:0] dq;
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : w
        (* ram_style = "block" *) reg [31:0] m [0:1023];
        reg [31:0] r = 32'd0;
        wire        we = inst | (cw & a[3:2] == g);
        wire [31:0] d  = inst ? inst_d[32 * g +: 32]
                              : {a[1:0] == 2'd3 ? wd : r[31:24], a[1:0] == 2'd2 ? wd : r[23:16], a[1:0] == 2'd1 ? wd : r[15:8], a[1:0] == 2'd0 ? wd : r[7:0]};
        always @(posedge clk) if (we) m[idx] <= d;
        always @(posedge clk_n) r <= m[idx];
        assign dq[32 * g +: 32] = r;
    end endgenerate
    (* ram_style = "block" *) reg [10:0] tm [0:1023];   // {valid, a[23:14]}
    reg [10:0] tq = 11'd0;
    reg [10:0] fl = 11'd0;                              // flush counter, b10 = done
    wire       flushing = ~fl[10];
    wire       tw = flushing | inst;
    wire [9:0]  ta = flushing ? fl[9:0] : idx;
    wire [10:0] td = flushing ? 11'd0 : {1'b1, a[23:14]};
    integer i;
    initial for (i = 0; i < 1024; i = i + 1) tm[i] = 11'd0;
    always @(posedge clk) if (tw) tm[ta] <= td;
    always @(posedge clk_n) tq <= tm[idx];
    always @(posedge clk) if (flush) fl <= 11'd0; else if (flushing) fl <= fl + 11'd1;
    assign hit = ~flushing & tq[10] & (tq[9:0] == a[23:14]);
    // byte select, 128 -> 8
    wire [31:0] dw = a[3] ? (a[2] ? dq[127:96] : dq[95:64]) : (a[2] ? dq[63:32] : dq[31:0]);
    wire [15:0] dh = a[1] ? dw[31:16] : dw[15:0];
    assign q = a[0] ? dh[15:8] : dh[7:0];

    // ------------------------------------------------------------------ write queue: 16 entries, grey pointers
    reg [31:0] wq [0:15];
    reg [4:0]  wp = 5'd0, wpg = 5'd0;
    (* ASYNC_REG = "TRUE" *) reg [4:0] rpg_a = 5'd0, rpg_b = 5'd0;
    reg [4:0]  rp = 5'd0, rpg = 5'd0;
    (* ASYNC_REG = "TRUE" *) reg [4:0] wpg_a = 5'd0, wpg_b = 5'd0;
    wire       full = wpg == {~rpg_b[4:3], rpg_b[2:0]};
    wire       push = commit & wr & ~stall;
    wire [4:0] wp1 = wp + 5'd1, rp1 = rp + 5'd1;
    always @(posedge clk) begin
        rpg_a <= rpg; rpg_b <= rpg_a;
        if (push) begin wq[wp[3:0]] <= {a, wd}; wp <= wp1; wpg <= wp1 ^ {1'b0, wp1[4:1]}; end
    end
    always @(posedge ui_clk) begin
        wpg_a <= wpg; wpg_b <= wpg_a;
        if (wq_pop) begin rp <= rp1; rpg <= rp1 ^ {1'b0, rp1[4:1]}; end
    end
    assign wq_empty = rpg == wpg_b;
    assign wq_q = wq[rp[3:0]];

    // ------------------------------------------------------------------ misses
    (* ASYNC_REG = "TRUE" *) reg [1:0] s1 = 2'b00, s2 = 2'b00;      // two flops at 28.6 MHz
    always @(posedge clk28) begin s1 <= {s1[0], f_done1}; s2 <= {s2[0], f_done2}; end
    reg d1 = 1'b0, d2 = 1'b0;
    wire ev1 = s1[1] != d1, ev2 = s2[1] != d2;
    reg        filling = 1'b0;                          // f_data1 will be the line of f_line
    reg        sb_pend = 1'b0, sb_ok = 1'b0, sb_bad = 1'b0;
    reg [19:0] sb_line = 20'd0;
    wire [19:0] line = a[23:4];
    wire       miss = rd & ~hit & ~flushing;
    wire       sb_hit = sb_ok & (sb_line == line);
    wire       take1 = filling & ev1;                   // the line we wait for
    wire       take2 = miss & ~filling & sb_hit;        // the line is in the stream buffer
    assign inst = (take1 & ~flushing) | take2;
    assign inst_d = take1 ? f_data1 : f_data2;
    wire       wsb = push & (a[23:4] == sb_line);
    assign stall = (rd & ~hit) | (wr & full) | ((rd | wr) & flushing);
    assign idle = ~filling & ~sb_pend & (wpg == rpg_b);
    always @(posedge clk) begin
        if (ev1) d1 <= ~d1;
        if (ev2) d2 <= ~d2;
        if (take1) filling <= 1'b0;
        if (ev2) begin sb_pend <= 1'b0; sb_ok <= ~sb_bad & ~wsb; end
        else if (wsb) begin sb_ok <= 1'b0; if (sb_pend) sb_bad <= 1'b1; end
        if (take2) begin                                // use it and fetch the one behind it
            sb_ok <= 1'b0; sb_pend <= 1'b1; sb_bad <= 1'b0; sb_line <= line + 20'd1;
            f_line <= line + 20'd1; f_first <= 1'b0; f_tgl <= ~f_tgl;
        end else if (miss & ~filling & ~sb_pend) begin
            filling <= 1'b1; sb_ok <= 1'b0; sb_pend <= 1'b1; sb_bad <= 1'b0; sb_line <= line + 20'd1;
            f_line <= line; f_first <= 1'b1; f_tgl <= ~f_tgl;
            n_miss <= n_miss + 32'd1;
        end
        if (flushing) begin sb_ok <= 1'b0; sb_bad <= 1'b1; end
    end
    // ------------------------------------------------------------------ refresh credit: + 1 a tick stalled, - 5 every 50 ticks
    reg [6:0] credit = 7'd0;
    reg [5:0] t50 = 6'd0;
    always @(posedge clk) begin
        t50 <= (t50 == 6'd49) ? 6'd0 : t50 + 6'd1;
        refresh_skip <= credit >= 7'd5;
        if (flush) credit <= 7'd0;
        else if (t50 == 6'd49 && credit >= 7'd5) credit <= credit - 7'd5;
        else if (stall && !credit[6]) credit <= credit + 7'd1;
    end
endmodule
