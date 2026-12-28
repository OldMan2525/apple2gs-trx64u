// The Mega II's RAM, banks E0 / E1, as far as the video circuits read it: E0:0000-5FFF (text and hires pages) and E1:0000-9FFF (the same plus Super
// Hi-Res, 32 KB at 2000). That is 64 KB = 16 RAMB36 instead of 32; the rest (E0:6000-FFFF, E1:A000-FFFF) is DDR2 behind the CPU's cache (gs_mem.v,
// iigs.sv `slow_ddr`). Port A is the CPU (clk_14M), port B the video (clk_28M, one read per enable). The address is {bank bit 0, 16 bit address}.
//   E1:0000-9FFF -> 0000-9FFF      E0:0000-5FFF -> A000-FFFF
`timescale 1ns / 1ps
module gs_slowram (
    input  wire        clock_a,
    input  wire [16:0] address_a,
    input  wire [7:0]  data_a,
    output reg  [7:0]  q_a,
    input  wire        wren_a,
    input  wire        enable_a,
    output wire        in_bram_a,
    input  wire        clock_b,
    input  wire [16:0] address_b,
    output reg  [7:0]  q_b,
    input  wire        enable_b
);
    function in_range(input [16:0] a);
        in_range = a[16] ? (a[15:13] < 3'd5) : (a[15:13] < 3'd3);
    endfunction
    function [15:0] fold(input [16:0] a);
        fold = {a[16] ? a[15:13] : a[15:13] + 3'd5, a[12:0]};
    endfunction
    assign in_bram_a = in_range(address_a);
    (* ram_style = "block" *) reg [7:0] mem [0:65535];
`ifndef SYNTHESIS                       // Vivado: a block RAM starts with zeroes anyway, and 65536 turns are its loop limit
    integer i;
    initial for (i = 0; i < 65536; i = i + 1) mem[i] = 8'h00;
`endif
    wire [15:0] aa = fold(address_a), ab = fold(address_b);
    wire        wa = wren_a & enable_a & in_bram_a;
    always @(posedge clock_a) begin
        if (wa) mem[aa] <= data_a;
        q_a <= mem[aa];
    end
    always @(posedge clock_b) if (enable_b) q_b <= mem[ab];
endmodule
