// Cards of the upstream machine this core leaves out (they cost more logic than the 50T has, need firmware images that cannot be shipped, or a Linux side the C64U
// does not have): the modules iigs.sv instantiates, with every output at its idle value. The machine's own switches for them are tied off in gs_top.v as well.
// Generated from the upstream port lists (the commit is in rtl/NOTICE).
`timescale 1ns / 1ps

module hayes_modem (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire listen_enable,
    input wire force_auto_ans,
    input wire scc_txd,
    output wire scc_rxd,
    input wire scc_rts_n,
    input wire scc_sw_rts_n,
    input wire scc_dtr_n,
    output wire scc_cts_n,
    output wire scc_dcd,
    input wire [23:0] scc_baud_div,
    input wire [30:0] scc_uart_setup,
    output wire hps_txd,
    input wire hps_rxd,
    output wire hps_rts_n,
    input wire hps_cts_n,
    output wire hps_dtr_n,
    input wire hps_dsr_n,
    input wire [31:0] hps_uart_speed
);
    assign scc_rxd = 1'b1;
    assign scc_cts_n = 0;
    assign scc_dcd = 0;
    assign hps_txd = 1'b1;
    assign hps_rts_n = 1'b1;
    assign hps_dtr_n = 1'b1;
endmodule

module super_serial_card (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire turbo_57k6,
    input wire io_sel,
    input wire rom_sel,
    input wire c8_sel,
    input wire [10:0] addr11,
    input wire [7:0] addr,
    input wire we,
    input wire [7:0] din,
    output wire [7:0] dout,
    input wire cycle_end,
    output wire irq,
    output wire txd,
    input wire rxd,
    output wire rts_n,
    output wire fifo_rts_n,
    output wire sw_rts_n,
    output wire dtr_n,
    input wire cts_n,
    input wire dcd,
    input wire dsr_n,
    output wire [23:0] baud_div,
    output wire [30:0] uart_setup
);
    assign dout = 0;
    assign irq = 0;
    assign txd = 1'b1;
    assign rts_n = 1'b1;
    assign fifo_rts_n = 1'b1;
    assign sw_rts_n = 0;
    assign dtr_n = 1'b1;
    assign baud_div = 0;
    assign uart_setup = 0;
endmodule

module passport_midi (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire ph0_en,
    input wire bus_ce,
    input wire dev_sel,
    input wire [3:0] addr,
    input wire we,
    input wire [7:0] din,
    output wire [7:0] dout,
    output wire irq,
    output wire midi_tx,
    input wire midi_rx
);
    assign dout = 0;
    assign irq = 0;
    assign midi_tx = 1'b1;
endmodule

module uthernet2 (
    input clk,
    input reset,
    input enable,
    input sel,
    input [1:0] reg_a,
    input we,
    input [7:0] din,
    output wire [7:0] dout,
    input cycle_end,
    output stall,
    input DDRAM_BUSY,
    output [7:0] DDRAM_BURSTCNT,
    output wire [28:0] DDRAM_ADDR,
    input [63:0] DDRAM_DOUT,
    input DDRAM_DOUT_READY,
    output wire DDRAM_RD,
    output wire [63:0] DDRAM_DIN,
    output wire [7:0] DDRAM_BE,
    output wire DDRAM_WE
);
    assign dout = 0;
    assign stall = 0;
    assign DDRAM_BURSTCNT = 0;
    assign DDRAM_ADDR = 0;
    assign DDRAM_RD = 0;
    assign DDRAM_DIN = 0;
    assign DDRAM_BE = 0;
    assign DDRAM_WE = 0;
endmodule

module twgs_card (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire [7:0] bank,
    input wire [15:0] addr,
    input wire we,
    input wire phi2,
    input wire vda,
    input wire vpa,
    input wire [7:0] wr_data,
    input wire cyareg7,
    input wire [2:0] turbo_code,
    input wire host_irq_en,
    input wire host_gfx_en,
    input wire host_snd_en,
    output wire gfx_en,
    output wire snd_en,
    input wire boot_armed,
    input wire nmi_armed,
    output wire sel,
    output wire [7:0] dout,
    output wire accel_en,
    output wire [2:0] speed_code,
    output wire [2:0] cfg_speed_code,
    output wire cache_enable,
    output wire irq_logic_en,
    input wire [4:0] bk_addr,
    input wire bk_wr,
    input wire [7:0] bk_data,
    output wire [7:0] bk_q,
    output wire nv_dirty_stb
);
    assign gfx_en = 0;
    assign snd_en = 0;
    assign sel = 0;
    assign dout = 0;
    assign accel_en = 0;
    assign speed_code = 0;
    assign cfg_speed_code = 0;
    assign cache_enable = 0;
    assign irq_logic_en = 0;
    assign bk_q = 0;
    assign nv_dirty_stb = 0;
endmodule

module phasor (
    input wire clk,
    input wire reset,
    input wire cold_reset,
    input wire ph0_en,
    input wire q3_en,
    input wire bus_ce,
    input wire [1:0] card_mode,
    input wire [1:0] vol_sel,
    input wire io_sel,
    input wire dev_sel,
    input wire we,
    input wire [7:0] addr,
    input wire [7:0] din,
    input wire [7:0] float_bus,
    output wire [7:0] dout,
    output wire dout_oe,
    output wire irq,
    output wire signed [15:0] audio_l,
    output wire signed [15:0] audio_r
);
    assign dout = 0;
    assign dout_oe = 0;
    assign irq = 0;
    assign audio_l = 0;
    assign audio_r = 0;
endmodule
