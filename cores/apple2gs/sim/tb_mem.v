// tb_mem: the CPU's memory path (gs_mem + gs_ddr) under random load against a plain array: a DDR2 model with random ready gaps and latency, a CPU that works at 1 to 5 clocks a
// cycle (14.3 .. 2.8 MHz), code-like runs, loops, byte writes into cached, uncached and just prefetched lines, and the auxiliary port in between.
`timescale 1ns / 1ps
module tb_mem;
    parameter SEED = 1, N = 120000;
    reg c28 = 0, c14 = 0; always #17.46 c28 = ~c28; always @(posedge c28) c14 <= ~c14; wire c14n = ~c14;
    reg ui = 0; always #6.67 ui = ~ui;
    reg [7:0] gold [0:(1<<18)-1];                 // 256 KB of the region are used, spread over four 64 KB pieces with different tags
    reg [127:0] ddr [0:(1<<14)-1];
    integer i, s = SEED, err = 0, n = 0, stalls = 0, ticks = 0;
    function [17:0] f(input [23:0] a); f = {a[22:21], a[15:0]}; endfunction
    reg [23:0] a = 0; reg rd = 0, wr = 0, commit = 0; reg [7:0] wd = 0; wire [7:0] q; wire stall; reg flush = 1;
    wire [31:0] wq_q; wire wqe, wqp, ft, ff, d1, d2; wire [19:0] fl; wire [127:0] fd1, fd2;
    gs_mem m (.clk(c14), .clk_n(c14n), .clk28(c28), .flush(flush), .a(a), .rd(rd), .wr(wr), .commit(commit & ~stall), .wd(wd), .q(q), .stall(stall), .refresh_skip(), .idle(), .ui_clk(ui), .wq_q(wq_q), .wq_empty(wqe),
        .wq_pop(wqp), .f_tgl(ft), .f_line(fl), .f_first(ff), .f_done1(d1), .f_done2(d2), .f_data1(fd1), .f_data2(fd2), .n_miss());
    reg xt = 0; reg [21:0] xl = 0; reg xw = 0; reg [15:0] xm = 0; reg [127:0] xd = 0; wire xdn; wire [127:0] xr;
    wire [26:0] ca; wire [2:0] cc; wire ce; reg cr = 0; wire [127:0] cwd; wire [15:0] cwm; wire cww; reg [127:0] crd = 0; reg crv = 0; reg uirst = 0;
    gs_ddr d (.ui_clk(ui), .ui_rst(uirst), .wq_q(wq_q), .wq_empty(wqe), .wq_pop(wqp), .f_tgl(ft), .f_line(fl), .f_first(ff), .f_done1(d1), .f_done2(d2), .f_data1(fd1), .f_data2(fd2),
        .x_tgl(xt), .x_line(xl), .x_we(xw), .x_wmask(xm), .x_wdata(xd), .x_done(xdn), .x_rdata(xr), .c_addr(ca), .c_cmd(cc), .c_en(ce), .c_rdy(cr), .c_wdf_data(cwd), .c_wdf_mask(cwm), .c_wdf_wren(cww), .c_rd_data(crd), .c_rd_valid(crv));
    // DDR2 model: reads come back in order after 12 .. 40 clocks
    reg [127:0] pq [0:15]; integer pt [0:15]; integer pw = 0, pr = 0, tu = 0, last = 0;
    wire [23:0] byte_a = {ca[22:3], 4'd0}; wire [13:0] li = {ca[21:20], ca[14:3]};
    always @(posedge ui) begin
        tu <= tu + 1; cr <= ($random(s) & 7) != 0; crv <= 0;
        if (ce && cr) begin
            if (cc == 0) begin for (i = 0; i < 16; i = i + 1) if (!cwm[i]) ddr[li][8*i +: 8] = cwd[8*i +: 8]; end
            else begin pq[pw & 15] = ddr[li]; last = (tu + 12 + ($random(s) & 31) > last) ? tu + 12 + ($random(s) & 15) : last + 1; pt[pw & 15] = last; pw = pw + 1; end
        end
        if (pr != pw && pt[pr & 15] <= tu) begin crd <= pq[pr & 15]; crv <= 1; pr = pr + 1; end
    end
    // the auxiliary port reads lines the CPU does not touch (piece 3, upper half) and writes them
    integer xk = 0; reg [127:0] xref [0:15]; reg xbusy = 0; reg xs1 = 0, xs2 = 0; integer xi = 0;
    always @(posedge c14) begin
        xs1 <= xdn; xs2 <= xs1;
        if (xbusy && xs2 == xt) begin xbusy <= 0; if (!xw && xr !== xref[xi]) begin err = err + 1; $display("aux read %0d wrong", xi); end end
        else if (!xbusy && ($random(s) & 63) == 0 && !flush) begin
            xi = $random(s) & 15; xl <= {2'b00, 4'b0110, 4'b0000, 8'hFF, 4'd0} + xi; xw <= $random(s) & 1; xm <= 0; xbusy <= 1; xt <= ~xt; xk = xk + 1;
        end
    end
    always @(xt) if (xw) begin xd = {$random(s), $random(s), $random(s), $random(s)}; xref[xi] = xd; end
    reg [23:0] pc = 0; integer sp, k, op; reg [7:0] want;
    task cyc(input [23:0] ad, input w, input [7:0] dat);          // one bus cycle: address right after the clock edge, commit on the sp-th edge
        begin
            #1 a = ad; rd = ~w; wr = w; wd = dat; commit = 0;
            for (k = 1; k < sp; k = k + 1) begin @(posedge c14); ticks = ticks + 1; end
            #1 commit = 1; want = gold[f(ad)];
            #60;                                                  // just before the next edge
            while (stall) begin @(posedge c14); #61; stalls = stalls + 1; ticks = ticks + 1; end
            if (!w && q !== want) begin err = err + 1; if (err < 10) $display("%0t read %06x: %02x, expected %02x (cycle %0d)", $time, ad, q, want, n); end
            @(posedge c14); ticks = ticks + 1; if (w) gold[f(ad)] = dat;
            #0.5 commit = 0; n = n + 1;
        end
    endtask
    initial begin
        for (i = 0; i < (1<<18); i = i + 1) gold[i] = $random(s);
        for (i = 0; i < (1<<14); i = i + 1) for (k = 0; k < 16; k = k + 1) ddr[i][8*k +: 8] = gold[i*16+k];
        for (i = 0; i < 16; i = i + 1) xref[i] = ddr[{2'b11, 8'hFF, 4'd0} + i];
        repeat (20) @(posedge c14); flush = 0; sp = 1;
        while (n < N) begin
            if (($random(s) & 127) == 0) sp = 1 + ($random(s) & 3) + (($random(s) & 3) == 0);
            op = $random(s) & 31;
            if (op < 20) begin cyc(pc, 0, 0); pc = pc + 1; end
            else if (op < 22) pc = pc - ($random(s) & 63);
            else if (op == 22) pc = {1'b0, $random(s) & 2'b11, 5'd0, $random(s) & 16'hFFFF};
            else if (op < 27) cyc({1'b0, 2'd0, 5'd0, 3'b101, $random(s) & 13'h1FFF}, 1, $random(s));
            else if (op < 29) cyc(pc + ($random(s) & 31), 1, $random(s));              // self modifying, also ahead of the code
            else if (op == 29) begin i = $random(s) & 16'hFFF0; repeat (24) begin cyc({8'h20, i[15:0]}, 1, $random(s)); i = i + 1; end end    // a block move
            else cyc({1'b0, 2'd0, 5'd0, 3'b101, $random(s) & 13'h1FFF}, 0, 0);
            pc = {1'b0, pc[22:21], 5'd0, pc[15:0] & (pc[22:21] == 2'd3 ? 16'h7FFF : 16'hFFFF)};
        end
        repeat (200) @(posedge c14);
        // everything written must be in the DDR2
        for (i = 0; i < (1<<18); i = i + 1) if (i < 18'h3FF00 && ddr[i >> 4][8*(i & 15) +: 8] !== gold[i]) begin err = err + 1; if (err < 20) $display("DDR2 %05x: %02x, expected %02x", i, ddr[i>>4][8*(i&15) +: 8], gold[i]); end
        $display("%s tb_mem seed %0d: %0d cycles, %0d stall ticks of %0d, %0d aux jobs, %0d errors", err ? "FAIL" : "PASS", SEED, n, stalls, ticks, xk, err);
        $finish;
    end
endmodule
