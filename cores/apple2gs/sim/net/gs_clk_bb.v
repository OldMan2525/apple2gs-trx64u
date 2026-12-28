// gs_clk without its PLL: the netlist keeps the instance, the bench brings the clocks (tb_start.v)
(* black_box *) module gs_clk (input wire clk100, output wire clk14, output wire clk14n, output wire clk28, output wire locked);
endmodule
