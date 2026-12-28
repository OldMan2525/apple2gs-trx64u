// The machine's clocks from the host's 100 MHz (cores/acorn26 has the same VCO): 100 / 5 * 63 = 1260 MHz, / 44 = 28.63636 MHz (the IIgs' 28.636 MHz master clock),
// / 88 = 14.31818 MHz, and 14.31818 MHz a half period later (gs_mem.v). One PLL, so the three are edge aligned and timed against each other; every other clock is
// asynchronous to them (mono/gs_clocks.xdc). GS_SIM_CLK: the benches make them with delays.
`timescale 1ns / 1ps
module gs_clk (
    input  wire clk100,
    output wire clk14, clk14n, clk28,
    output wire locked
);
`ifdef GS_SIM_CLK
    reg a = 1'b0, b = 1'b0;
    always #17.460 a = ~a;                              // 28.636 MHz
    always @(posedge a) b <= ~b;
    assign clk28 = a; assign clk14 = b; assign clk14n = ~b; assign locked = 1'b1;
`else
    wire gs_pll_fb, gs_pll_28, gs_pll_14, gs_pll_14n;
    PLLE2_BASE #(.CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(5), .CLKFBOUT_MULT(63), .CLKOUT0_DIVIDE(44), .CLKOUT1_DIVIDE(88), .CLKOUT2_DIVIDE(88), .CLKOUT2_PHASE(180.0)) gs_pll (
        .CLKIN1(clk100), .CLKFBIN(gs_pll_fb), .CLKFBOUT(gs_pll_fb), .CLKOUT0(gs_pll_28), .CLKOUT1(gs_pll_14), .CLKOUT2(gs_pll_14n), .CLKOUT3(), .CLKOUT4(), .CLKOUT5(),
        .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0));
    BUFG b28 (.I(gs_pll_28), .O(clk28));
    BUFG b14 (.I(gs_pll_14), .O(clk14));
    BUFG b14n (.I(gs_pll_14n), .O(clk14n));
`endif
endmodule
