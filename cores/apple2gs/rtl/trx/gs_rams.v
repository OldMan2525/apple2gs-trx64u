// The RAM shapes of the Apple IIgs core, each in the form of Vivado's language templates (rix notes/core-porting-lessons.md: Vivado can build a RAM
// unlike its RTL when the form is unusual). Module names `rom`, `bram` and `syncram` are what the vendored upstream files instantiate.
//   rom       synchronous ROM from a hex file
//   bram      true dual port, one clock per port, write first (upstream rtl/bram.sv + the enables the Quartus version has)
//   syncram   64 KB single port (the DOC's sound RAM: 16 RAMB36)
//   gs_ram2   simple dual port: one write port, one read port
`timescale 1ns / 1ps
module rom #(parameter AW = 16, parameter DW = 8, parameter memfile = "none") (
    input  wire          clock, ce,
    output reg  [DW-1:0] q,
    input  wire [AW-1:0] address
);
    reg [DW-1:0] d [0:(1<<AW)-1];
    initial $readmemh(memfile, d);
    always @(posedge clock) if (ce) q <= d[address];
endmodule

module bram #(parameter width_a = 8, parameter widthad_a = 10) (
    input  wire                 clock_a, wren_a,
    input  wire [widthad_a-1:0] address_a,
    input  wire [width_a-1:0]   data_a,
    output reg  [width_a-1:0]   q_a,
    input  wire                 enable_a,
    input  wire                 clock_b, wren_b,
    input  wire [widthad_a-1:0] address_b,
    input  wire [width_a-1:0]   data_b,
    output reg  [width_a-1:0]   q_b,
    input  wire                 enable_b
);
    reg [width_a-1:0] mem [0:(1<<widthad_a)-1];
    integer i;
    initial for (i = 0; i < (1<<widthad_a); i = i + 1) mem[i] = 0;
    always @(posedge clock_a) begin
        if (wren_a) begin mem[address_a] <= data_a; q_a <= data_a; end
        else q_a <= mem[address_a];
    end
    always @(posedge clock_b) begin
        if (wren_b) begin mem[address_b] <= data_b; q_b <= data_b; end
        else q_b <= mem[address_b];
    end
endmodule

module syncram (
    input  wire        clk, we,
    input  wire [7:0]  data_in,
    input  wire [15:0] addr,
    output reg  [7:0]  data_out
);
    (* ram_style = "block" *) reg [7:0] ram [0:65535];
`ifndef SYNTHESIS                       // Vivado: a block RAM starts with zeroes anyway, and 65536 turns are its loop limit
    integer i;
    initial for (i = 0; i < 65536; i = i + 1) ram[i] = 8'h00;
`endif
    always @(posedge clk) begin
        if (we) ram[addr] <= data_in;
        data_out <= ram[addr];
    end
endmodule

module gs_ram2 #(parameter AW = 9, parameter DW = 8) (
    input  wire          wclk, we,
    input  wire [AW-1:0] wa,
    input  wire [DW-1:0] wd,
    input  wire          rclk, re,
    input  wire [AW-1:0] ra,
    output reg  [DW-1:0] rq
);
    (* ram_style = "block" *) reg [DW-1:0] m [0:(1<<AW)-1];
    integer i;
    initial begin rq = 0; for (i = 0; i < (1<<AW); i = i + 1) m[i] = 0; end
    always @(posedge wclk) if (we) m[wa] <= wd;
    always @(posedge rclk) if (re) rq <= m[ra];
endmodule
