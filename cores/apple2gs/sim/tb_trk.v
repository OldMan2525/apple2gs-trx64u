// gs_trk + gs_aux: the machine writes a whole track bit by bit (read, change, write of a byte, as flux_drive.v does it) at the 3.5" rate, 28 clocks a bit; what arrives in the DDR2 must be the same bits.
//   iverilog -g2012 -s tb_trk -P tb_trk.LAT=8 -P tb_trk.CELL=28 -o /tmp/t sim/tb_trk.v rtl/trx/gs_trk.v rtl/trx/gs_aux.v && vvp /tmp/t
// LAT = DDR2 turnaround in 28 MHz clocks beside the synchronisers. Board, 2026-12-28: formatting a 3.5" disk failed because a write threw away the line that was on its way.
`timescale 1ns / 1ps
module tb_trk;
    parameter LAT = 8, CELL = 28, NBITS = 12000;
    reg clk28 = 0, clk = 0; always #17.46 clk28 = ~clk28; always @(posedge clk28) clk <= ~clk;
    reg rst = 1; reg [3:0] mounted = 0; reg [31:0] id4 = 32'h00_00_00_00;
    reg [16:0] pos = 0; wire [15:0] ad = {2'b0, pos[16:3]};
    wire [67:0] count4; wire [3:0] valid4, loaded4; wire [7:0] data;
    reg we = 0; reg [15:0] wa = 0; reg [7:0] wd = 0;
    wire x_req, x_we, x_done, b_v, x_tgl, ax_we; wire [21:0] x_line, ax_line; wire [3:0] x_ix, b_ix; wire [7:0] x_byte, b;
    wire [15:0] mask; wire [127:0] awd; reg [127:0] ard = 0; reg adone = 0;
    gs_trk dut (.clk(clk), .rst(rst), .mounted(mounted), .sel(2'd2), .id4(id4), .addr4({16'd0, ad, 32'd0}), .count4(count4), .valid4(valid4), .loaded4(loaded4), .data(data),
        .we4({1'b0, we, 2'b00}), .waddr4({16'd0, wa, 32'd0}), .wdata4({8'd0, wd, 16'd0}), .dq_tgl(1'b0), .dq_idx(7'd0), .dq_byte(), .dq_done(), .wr_seq(), .busy(),
        .x_req(x_req), .x_we(x_we), .x_line(x_line), .x_ix(x_ix), .x_byte(x_byte), .x_done(x_done), .b_v(b_v), .b_ix(b_ix), .b(b));
    gs_aux aux (.clk(clk), .clk28(clk28), .t_req(x_req), .t_we(x_we), .t_line(x_line), .t_ix(x_ix), .t_byte(x_byte), .t_done(x_done), .t_v(b_v), .h_req(1'b0), .h_we(1'b0), .h_line(22'd0), .h_byte(8'd0),
        .h_done(), .h_v(), .b_ix(b_ix), .b(b), .x_tgl(x_tgl), .x_line(ax_line), .x_we(ax_we), .x_wmask(mask), .x_wdata(awd), .x_done(adone), .x_rdata(ard));
    reg [127:0] mem [0:1023]; reg [2:0] ts = 0; integer c = 0, i, k, bad = 0;
    wire tab = ax_line[17:0] >= 18'h3F000;
    always @(posedge clk28) begin
        ts <= {ts[1:0], x_tgl};
        if (ts[2] != ts[1]) c <= LAT + ($random & 3);
        if (c == 1) begin
            if (ax_we) begin for (k = 0; k < 16; k = k + 1) if (!mask[k]) mem[ax_line[9:0]][8 * k +: 8] <= awd[8 * k +: 8]; end
            else ard <= tab ? {64'd0, 32'd0, 15'd0, 17'd76140} : mem[ax_line[9:0]];
            adone <= ~adone;
        end
        if (c != 0) c <= c - 1;
    end
    reg want [0:NBITS-1]; reg bt; reg [2:0] sh; reg [15:0] a1;
    initial begin
        for (i = 0; i < 1024; i = i + 1) mem[i] = {4{32'h5A3CC3A5}};
        for (i = 0; i < NBITS; i = i + 1) want[i] = $random;
        repeat (10) @(posedge clk); rst <= 0; mounted <= 4'b0100;
        repeat (2000) @(posedge clk);
        for (i = 0; i < NBITS; i = i + 1) begin
            sh = 3'd7 - pos[2:0]; a1 = ad;
            @(posedge clk); pos <= pos + 1;                                                     // strobe: the position moves on, the byte asked for before is there
            #1 wd <= want[i] ? data | (8'd1 << sh) : data & ~(8'd1 << sh); wa <= a1;
            @(posedge clk); we <= 1; @(posedge clk); we <= 0;
            repeat (CELL - 3 + (i % 11 < 7)) @(posedge clk);
        end
        repeat (4000) @(posedge clk);
        for (i = 0; i < NBITS; i = i + 1) if (mem[i >> 7][8 * ((i >> 3) & 15) + 7 - (i & 7)] !== want[i]) bad = bad + 1;
        $display("%s tb_trk LAT=%0d CELL=%0d: %0d of %0d bits wrong", bad ? "FAIL" : "PASS", LAT, CELL, bad, NBITS);
        $finish;
    end
endmodule
