// The first moments of a start, on the RTL (Verilator --timing) or on Vivado's netlist (iverilog + unisims): every address the CPU puts on its bus goes into addr.log (j_rdata), every
// transfer of the DDR2 port into ddr.log. scripts/netsim.sh compares the two runs. rom.hex: 262144 bytes, one a line.
`timescale 1ns / 1ps
module gs_clk (input wire clk100, output wire clk14, output wire clk14n, output wire clk28, output wire locked);
    reg c28 = 1'b0, c14 = 1'b0;
    always #17.460 c28 = ~c28;
    always @(posedge c28) c14 = ~c14;
    assign clk28 = c28; assign clk14 = c14; assign clk14n = ~c14; assign locked = 1'b1;
endmodule
module tb_start;
    integer us = 1000, fa, fd, i, t0;
    reg cpu = 0, ui = 0, sys = 0, mclk = 0, rreq = 1;
    always #5 cpu = ~cpu;
    always #6.667 ui = ~ui;
    always #15.28 sys = ~sys;
    always #40.69 mclk = ~mclk;
    reg cw_we = 0; reg [16:0] cw_addr = 0; reg [7:0] cw_wdata = 0;
    wire [31:0] j;
    wire [26:0] c_addr; wire [2:0] c_cmd; wire c_en; wire [127:0] c_wd; wire [15:0] c_wm;
    reg [127:0] c_rd = 0; reg c_rv = 0; reg rr = 0;
    wire c_rdy = c_en & rr;
    wire e_en;
    gs_top top (.sys_clk(sys), .sys_rst(1'b0), .cpu_clk(cpu), .cpu_rst(1'b0), .mclk(mclk), .ui_clk(ui), .ui_rst(1'b0), .reset_req(rreq), .halt_req(1'b0), .halted(), .running(),
        .c64_keys(64'd0), .joy1(5'd0), .joy2(5'd0), .pix_x(), .pix_y(), .av_v60(), .audio_sample_en(1'b0), .audio_l(), .audio_r(),
        .cw_we(cw_we), .cw_re(1'b0), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(), .cw_ack(), .px_we(), .px_re(), .px_rdata(8'd0), .build(32'd0), .ddr_cal(64'd0), .j_rdata(j), .drive_leds(),
        .e_addr(), .e_cmd(), .e_en(e_en), .e_rdy(e_en), .e_wdf_data(), .e_wdf_mask(), .e_wdf_wren(),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wd), .c_wdf_mask(c_wm), .c_wdf_wren(), .c_rd_data(c_rd), .c_rd_valid(c_rv));
    // the DDR2: 9 MB from 0x01000000, noise at the start; reads answered in order after 12 to 15 ui clocks
    reg [7:0] rom [0:262143];
    reg [127:0] m [0:589823];                       // 16 byte lines
    reg [127:0] q [0:63]; integer qt [0:63]; integer qw = 0, qr = 0, now = 0;
    wire [19:0] ln = c_addr[22:3];                  // 16 bit words -> lines, without the base
    reg [127:0] w; reg [31:0] seed = 32'h1234567;
    always @(posedge ui) begin
        now <= now + 1; c_rv <= 1'b0;
        seed = seed ^ (seed << 13); seed = seed ^ (seed >> 17); seed = seed ^ (seed << 5);
        rr <= seed[2:0] != 3'd0;
        if (c_rdy) begin
            if (c_cmd == 3'b000) begin
                w = m[ln]; for (i = 0; i < 16; i = i + 1) if (!c_wm[i]) w[8 * i +: 8] = c_wd[8 * i +: 8];
                m[ln] = w; $fwrite(fd, "W %h %h %h\n", {ln, 4'h0}, c_wm, c_wd);
            end else begin q[qw & 63] = m[ln]; qt[qw & 63] = now + 12 + {30'd0, seed[4:3]}; qw = qw + 1; $fwrite(fd, "R %h %h\n", {ln, 4'h0}, m[ln]); end
        end
        if (qr != qw && now >= qt[qr & 63]) begin c_rd <= q[qr & 63]; c_rv <= 1'b1; qr = qr + 1; end
    end
    reg [23:0] last = 24'hFFFFFF; reg on = 0; integer n = 0;
    always @(negedge ui) if (on && j[23:0] !== last) begin last <= j[23:0]; $fwrite(fa, "%h %0d\n", j[23:0], $time / 1000 - t0); n = n + 1; end
    task wr(input [16:0] a, input [7:0] d); begin @(posedge cpu); #1 cw_addr = a; cw_wdata = d; cw_we = 1; @(posedge cpu); #1 cw_we = 0; repeat (12) @(posedge cpu); end endtask
    integer k; reg [31:0] s2;
    initial begin
        if (!$value$plusargs("us=%d", us)) us = 1000;
        fa = $fopen("addr.log", "w"); fd = $fopen("ddr.log", "w"); t0 = 0;
        $readmemh("rom.hex", rom);
        s2 = 32'h89ABCDE;
        for (k = 0; k < 589824; k = k + 1) begin s2 = s2 ^ (s2 << 13); s2 = s2 ^ (s2 >> 17); s2 = s2 ^ (s2 << 5); m[k] = {s2, ~s2, s2 ^ 32'h5A5A1234, s2 + 32'h13572468}; end
        for (k = 0; k < 262144; k = k + 1) begin w = m[(k >> 4) + 20'h80000]; w[8 * (k & 15) +: 8] = rom[k]; m[(k >> 4) + 20'h80000] = w; end
        #500;
        wr(17'h0A0, 8'h03); wr(17'h0A1, 8'h10); wr(17'h0A2, 8'h00); wr(17'h0A4, 8'h17); #20000;
        wr(17'h0A0, 8'h13); #2000; rreq = 0; #20000; on = 1; t0 = $time / 1000; wr(17'h0A0, 8'h10);
        for (k = 0; k < us; k = k + 1) begin #1000; if (k % 50 == 49) begin $display("%0d us, %0d addresses, now %h", k + 1, n, j[23:0]); $fflush(fa); $fflush(fd); end end
        $fclose(fa); $fclose(fd); $finish;
    end
endmodule
