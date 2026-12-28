// The whole core for the system bench: gs_top with the machine clocks from the C++ side
`timescale 1ns / 1ps
module gs_clk (input wire clk100, output wire clk14, clk14n, clk28, output wire locked);
    assign clk28 = sim_top.c28; assign clk14 = sim_top.c14; assign clk14n = ~sim_top.c14; assign locked = 1'b1;
endmodule
module sim_top (
    input wire c28 /* verilator public_flat_rd */, input wire cpu, ui, sys, mclk,
    input wire halt, rreq, output wire halted, running,
    input wire [63:0] keys, input wire [4:0] joy1, joy2,
    input wire cw_we, cw_re, input wire [16:0] cw_addr, input wire [7:0] cw_wdata, output wire [7:0] cw_rdata, output wire cw_ack,
    input wire ase, output wire signed [23:0] al, ar,
    output wire [26:0] e_addr, output wire [2:0] e_cmd, output wire e_en, input wire e_rdy, output wire [127:0] e_wdf_data,
    output wire [26:0] c_addr, output wire [2:0] c_cmd, output wire c_en, input wire c_rdy, output wire [127:0] c_wdf_data, output wire [15:0] c_wdf_mask, input wire [127:0] c_rd_data, input wire c_rd_valid,
    output wire [9:0] pix_x, output wire [8:0] pix_y, output wire v60
);
    reg c14 /* verilator public_flat_rd */ = 1'b0;
    always @(posedge c28) c14 <= ~c14;
    gs_top top (.sys_clk(sys), .sys_rst(1'b0), .cpu_clk(cpu), .cpu_rst(1'b0), .mclk(mclk), .ui_clk(ui), .ui_rst(1'b0), .reset_req(rreq), .halt_req(halt), .halted(halted), .running(running),
        .c64_keys(keys), .joy1(joy1), .joy2(joy2), .pix_x(pix_x), .pix_y(pix_y), .av_v60(v60), .audio_sample_en(ase), .audio_l(al), .audio_r(ar),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(cw_ack), .px_we(), .px_re(), .px_rdata(8'd0), .build(32'd0), .ddr_cal(64'd0), .j_rdata(), .drive_leds(),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(), .e_wdf_wren(),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid));
endmodule
