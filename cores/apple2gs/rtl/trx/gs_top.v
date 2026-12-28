// gs_top: the Apple IIgs core inside the LARGE (flat) build, what cores/apple2gs/layer2_apple2gs.v wraps (shape of cores/x16/rtl/trx/x16_top.v).
//
// MACHINE: MiSTer-devel/Apple-IIgs_MiSTer's iigs.sv (65C816, FPI / Mega II, VGC, DOC 5503, ADB, clock and battery RAM, IWM with four drives, SCC, slot 7 hard disk,
//   ZipGS) in rtl/iigs (changed files) and rtl/src (as they are). The glue here replaces MiSTer's Apple-IIgs.sv, its SDRAM controller and its WOZ controllers.
// CLOCKS (gs_clk.v): clk14 14.318 MHz the machine, clk28 28.636 MHz the video, clk14n clk14 half a period later (the cache's read edge): one group. Everything else
//   (cpu_clk 100 MHz the application, ui_clk 75 MHz the DDR2, mclk audio, sys_clk the host) is asynchronous to them; every crossing is a toggle or 'two samples agree'.
// DDR2, byte offsets in the application's window (0x01000000):
//   0x0000000  fast RAM, banks 00-7F (8 MB)                0x0800000  ROM 03, 256 KB (banks FC-FF)      0x0840000  ROM 01, 128 KB (banks FE-FF)
//   0x0860000  E0 / E1, 128 KB (only the parts gs_slowram.v leaves out are used)                        0x0880000  the hard disk's staging sector
//   0x0900000  four frame buffers, 1 MB apart              0x1000000  four floppy slots, 4 MB apart (gs_trk.v)
// FRAME BUFFER: RGB565, 704 x 240, 1408 bytes a row; regs 0C0 FB_LATEST (b7 valid, b1:0), 0C1 FRAME_SEQ, 0C2-0C3 FB_OVERRUNS, 0C4-0C7 FB_BASE, 0C8-0CB FB_STRIDE.
// PAUSE (the host's halt for the menu, the application's freeze): the CPU is held in a memory read, never in an I/O access, whose side effects would repeat; the video and
//   the sound chip run on, the sound is muted.
`timescale 1ns / 1ps
module gs_top (
    input  wire        sys_clk, sys_rst, cpu_clk, cpu_rst, mclk, ui_clk, ui_rst,
    input  wire        reset_req,                   // sys_clk, level
    input  wire        halt_req,                    // sys_clk
    output wire        halted, running,             // sys_clk
    input  wire [63:0] c64_keys,                    // sys_clk, index col * 8 + row
    input  wire [4:0]  joy1, joy2,                  // sys_clk, 1 = up down left right fire
    output wire [9:0]  pix_x,
    output wire [8:0]  pix_y,
    output wire        av_v60,
    input  wire        audio_sample_en,             // mclk
    output reg  signed [23:0] audio_l = 24'sd0, audio_r = 24'sd0,
    input  wire        cw_we, cw_re,
    input  wire [16:0] cw_addr,
    input  wire [7:0]  cw_wdata,
    output wire [7:0]  cw_rdata,
    output wire        cw_ack,
    output wire        px_we, px_re,
    input  wire [7:0]  px_rdata,
    input  wire [31:0] build,
    input  wire [63:0] ddr_cal,
    output wire [31:0] j_rdata,
    output wire [3:0]  drive_leds,                  // clk14: motors
    // e_* : frame writer (ui_clk)
    output wire [26:0] e_addr, output wire [2:0] e_cmd, output wire e_en, input wire e_rdy,
    output wire [127:0] e_wdf_data, output wire [15:0] e_wdf_mask, output wire e_wdf_wren,
    // c_* : machine memory and disks (ui_clk)
    output wire [26:0] c_addr, output wire [2:0] c_cmd, output wire c_en, input wire c_rdy,
    output wire [127:0] c_wdf_data, output wire [15:0] c_wdf_mask, output wire c_wdf_wren,
    input  wire [127:0] c_rd_data, input wire c_rd_valid
);
    wire clk14, clk14n, clk28, pll_ok;
    gs_clk clks (.clk100(cpu_clk), .clk14(clk14), .clk14n(clk14n), .clk28(clk28), .locked(pll_ok));

    // ------------------------------------------------------------------ registers
    wire [7:0]  m_ctrl, m_cfg0, m_cfg1, m_cfg2; wire [15:0] m_pad1, m_pad2;
    wire        ms_stb; wire [7:0] ms_dx, ms_dy; wire [1:0] ms_btn;
    wire        rk_stb, rk_room; wire [7:0] rk;
    wire [3:0]  fmount, fwp; wire [15:0] fbt, fwseq; wire dq_tgl, dq_done; wire [6:0] dq_idx; wire [7:0] dq_byte;
    wire [3:0]  motor; wire [1:0] eject;
    wire [2:0]  hpresent, hro; wire [2:0] hev; wire [71:0] hsectors; wire [31:0] rtc;
    wire        nv_we, nv_dirty; wire [7:0] nv_a, nv_d, nv_q; wire ar_we; wire [11:0] ar_a; wire [7:0] ar_d;
    wire        mb_pend, mb_wr, mb_ack; wire [1:0] mb_unit; wire [3:0] mb_tag; wire [31:0] mb_lba;
    wire [31:0] n_miss; wire mem_idle; reg [23:0] st_pc = 24'd0; wire paused;
    wire [7:0]  rg_rdata; wire v60_c;
    gs_regs regs (.clk(cpu_clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(rg_rdata), .ack(cw_ack), .v60(v60_c), .clk_m(clk14),
        .m_ctrl(m_ctrl), .m_cfg0(m_cfg0), .m_cfg1(m_cfg1), .m_cfg2(m_cfg2), .m_pad1(m_pad1), .m_pad2(m_pad2),
        .m_ms_stb(ms_stb), .m_ms_dx(ms_dx), .m_ms_dy(ms_dy), .m_ms_btn(ms_btn), .m_rk_stb(rk_stb), .m_rk(rk), .m_rk_room(rk_room),
        .m_fmount(fmount), .m_fwp(fwp), .m_fbt(fbt), .m_fwseq(fwseq), .m_dq_tgl(dq_tgl), .m_dq_idx(dq_idx), .m_dq_byte(dq_byte), .m_dq_done(dq_done),
        .m_motor(motor), .m_eject(eject), .m_hpresent(hpresent), .m_hro(hro), .m_hev(hev), .m_hsectors(hsectors), .m_time(rtc),
        .m_nv_we(nv_we), .m_nv_a(nv_a), .m_nv_d(nv_d), .m_nv_q(nv_q), .m_nv_dirty(nv_dirty), .m_ar_we(ar_we), .m_ar_a(ar_a), .m_ar_d(ar_d),
        .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_tag(mb_tag), .mb_lba(mb_lba), .mb_ack(mb_ack),
        .st_pc(st_pc), .st_miss(n_miss), .st_idle(mem_idle), .st_paused(paused));
    // frame buffer / caps / build / calibration registers and the pixel layer's page (0x6000), as cores/x16
    wire        sel0 = !cw_addr[16] && cw_addr[15:12] == 4'h0;
    wire        sel6 = !cw_addr[16] && cw_addr[15:12] == 4'h6;
    assign px_we = cw_we & sel6;
    assign px_re = cw_re & sel6;
    wire [7:0]  fb_latest, fb_seq; wire [15:0] fb_over;
    (* ASYNC_REG = "TRUE" *) reg [31:0] f_a = 32'd0, f_b = 32'd0; reg [31:0] f_q = 32'd0;
    always @(posedge cpu_clk) begin f_a <= {fb_over, fb_seq, fb_latest}; f_b <= f_a; if (f_a == f_b) f_q <= f_b; end
    reg [7:0] q2 = 8'd0; reg own = 1'b0, p6 = 1'b0;
    localparam [31:0] FB_BASE = 32'h01900000, FB_STRIDE = 32'h00100000;
    always @(posedge cpu_clk) begin
        if (cw_re) begin
            own <= 1'b0; p6 <= sel6;
            if (sel0) case (cw_addr[11:0])
                12'h004: begin q2 <= 8'hC0; own <= 1'b1; end
                12'h005: begin q2 <= 8'h02; own <= 1'b1; end
                12'h008: begin q2 <= build[7:0];   own <= 1'b1; end
                12'h009: begin q2 <= build[15:8];  own <= 1'b1; end
                12'h00A: begin q2 <= build[23:16]; own <= 1'b1; end
                12'h00B: begin q2 <= build[31:24]; own <= 1'b1; end
                12'h020, 12'h021, 12'h022, 12'h023, 12'h024, 12'h025, 12'h026, 12'h027:
                    begin q2 <= ddr_cal[{cw_addr[2:0], 3'd0} +: 8]; own <= 1'b1; end
                12'h0C0: begin q2 <= f_q[7:0];   own <= 1'b1; end
                12'h0C1: begin q2 <= f_q[15:8];  own <= 1'b1; end
                12'h0C2: begin q2 <= f_q[23:16]; own <= 1'b1; end
                12'h0C3: begin q2 <= f_q[31:24]; own <= 1'b1; end
                12'h0C4: begin q2 <= FB_BASE[7:0];    own <= 1'b1; end
                12'h0C5: begin q2 <= FB_BASE[15:8];   own <= 1'b1; end
                12'h0C6: begin q2 <= FB_BASE[23:16];  own <= 1'b1; end
                12'h0C7: begin q2 <= FB_BASE[31:24];  own <= 1'b1; end
                12'h0C8: begin q2 <= FB_STRIDE[7:0];  own <= 1'b1; end
                12'h0C9: begin q2 <= FB_STRIDE[15:8]; own <= 1'b1; end
                12'h0CA: begin q2 <= FB_STRIDE[23:16]; own <= 1'b1; end
                12'h0CB: begin q2 <= FB_STRIDE[31:24]; own <= 1'b1; end
                default: ;
            endcase
        end
    end
    assign cw_rdata = p6 ? px_rdata : (own ? q2 : rg_rdata);
    assign j_rdata = {8'd0, st_pc};

    // ------------------------------------------------------------------ requests, keys and sticks into clk14
    (* ASYNC_REG = "TRUE" *) reg [1:0] rq_s = 2'b11, ht_s = 2'b00, lk_s = 2'b00;
    always @(posedge clk14) begin rq_s <= {rq_s[0], reset_req | sys_rst | cpu_rst}; ht_s <= {ht_s[0], halt_req}; lk_s <= {lk_s[0], pll_ok}; end
    wire por = ~lk_s[1];
    wire mhold = m_ctrl[3] | ht_s[1];
    (* ASYNC_REG = "TRUE" *) reg [73:0] k_a = 74'd0, k_b = 74'd0; reg [73:0] k_r = 74'd0;
    always @(posedge clk14) begin k_a <= {joy2, joy1, c64_keys}; k_b <= k_a; if (k_a == k_b) k_r <= k_b; end
    wire [10:0] ps2_key;
    gs_kbd kbd (.clk(clk14), .rst(por), .hold(mhold), .c64(k_r[63:0]), .padkeys(m_pad1[10:8] | m_pad2[10:8]), .raw_stb(rk_stb), .raw(rk), .raw_room(rk_room), .ps2_key(ps2_key));
    // the mouse as a PS/2 packet: {toggle, dy (up +), dx, y/x overflow, signs, 1, middle, right, left}
    reg [24:0] ps2_mouse = 25'd0; reg [1:0] mb_q = 2'd0;
    wire [8:0] my = 9'd0 - {ms_dy[7], ms_dy};
    always @(posedge clk14) begin
        mb_q <= ms_btn;
        if (ms_stb) ps2_mouse <= {~ps2_mouse[24], my[7:0], ms_dx, 2'b00, my[8], ms_dx[7], 1'b1, 1'b0, ms_btn};
        else if (mb_q != ms_btn) ps2_mouse <= {~ps2_mouse[24], 16'd0, 4'b0000, 1'b1, 1'b0, ms_btn};
    end
    // C64 sticks: port 2 is the IIgs' first stick (as the C64's games have it), port 1 the second; swapped by CFG1 b7. Pads: 1 = first stick, 2 = second (never swapped).
    wire [4:0] ja = m_cfg1[7] ? k_r[68:64] : k_r[73:69];
    wire [4:0] jb = m_cfg1[7] ? k_r[73:69] : k_r[68:64];
    function [31:0] stick(input [4:0] j, input [15:0] p, input h);          // [0] right [1] left [2] down [3] up [7:4] buttons
        stick = h ? 32'd0 : {24'd0, p[7:5], j[4] | p[4], j[0] | p[0], j[1] | p[1], j[2] | p[2], j[3] | p[3]};
    endfunction
    wire [31:0] joy_0 = stick(ja, m_pad1, mhold), joy_1 = stick(jb, m_pad2, mhold);

    // ------------------------------------------------------------------ resets
    wire kb_reset, kb_cold;
    wire hold = m_ctrl[0] | ~m_ctrl[4] | rq_s[1] | por;
    reg  cold_l = 1'b1;                                     // the reset under way is a power on
    always @(posedge clk14) cold_l <= (hold & m_ctrl[1]) | por | ~m_ctrl[4] | kb_cold;
    reg  reset = 1'b1;
    always @(posedge clk14) reset <= hold | m_ctrl[5] | kb_reset | kb_cold;

    // ------------------------------------------------------------------ the machine
    wire [7:0]  R, G, B; wire hb, vb, hs, vs, shrg, pix_shr;
    wire [15:0] au_l, au_r;
    wire        phi2, phi0, clk7, m_we, fast_ce, rom_ce, slow_ddr, slow_ddr_we;
    wire [23:0] top_addr; wire [1:0] rom_bank; wire [7:0] top_dout, top_din;
    wire        mem_stall, refresh_skip;
    wire [7:0]  t3, t4; wire [5:0] t1x, t2x; wire [8:0] q1, q2t; wire [15:0] a1, a2, a3, a4, wa1, wa2, wa3, wa4; wire [7:0] wb1, wb2, wb3, wb4; wire w1, w2, w3, w4;
    wire [67:0] tcount; wire [3:0] tvalid, tloaded; wire [7:0] tdata; wire [1:0] iwm_sel;
    wire        mo1, mo2, mo3, mo4, ej1, ej2;
    wire [31:0] hd_sector; wire [3:0] hd_rd, hd_wr, hd_mnt, hd_ack; wire hd_ro, hd_we; wire [63:0] hd_size; wire [8:0] hd_a; wire [7:0] hd_di, hd_do;
    // an eject command takes the disk out at once; the application sees the toggle and drops the image (a new mount write brings a disk back)
    reg [1:0] ej_off = 2'b00, ej_d = 2'b00;
    always @(posedge clk14) begin
        ej_d <= {ej2, ej1};
        ej_off <= (ej_off | ({ej2, ej1} & ~ej_d)) & fmount[3:2];
    end
    assign eject = {ej2, ej1} & ~ej_d;
    wire [3:0] disk = fmount & {~ej_off, 2'b11};
    assign motor = {mo4, mo3, mo2, mo1};
    assign drive_leds = motor;
    wire [7:0] ram_banks = m_cfg1[2:0] == 3'd1 ? 8'd64 : m_cfg1[2:0] == 3'd2 ? 8'd20 : m_cfg1[2:0] == 3'd3 ? 8'd16 : m_cfg1[2:0] == 3'd4 ? 8'd4 : 8'd128;
    // one video dot every second clk28, on the edge that clk14 has too
    reg tg14 = 1'b0, tg28 = 1'b0, ce_pix = 1'b0;
    always @(posedge clk14) tg14 <= ~tg14;
    always @(posedge clk28) begin tg28 <= tg14; ce_pix <= tg14 != tg28; end
    iigs machine (
        .reset(reset), .cold_reset(cold_l), .CLK_28M(clk28), .CLK_14M(clk14), .clk_vid(clk28), .ce_pix(ce_pix), .timestamp({1'b0, rtc}),
        .R(R), .G(G), .B(B), .HBlank(hb), .VBlank(vb), .HS(hs), .VS(vs), .SHRG(shrg), .PIX_SHR(pix_shr), .AUDIO_L(au_l), .AUDIO_R(au_r),
        .phi2(phi2), .phi0(phi0), .clk_7M(clk7), .top_addr(top_addr), .rom_bankaddr(rom_bank), .top_dout(top_dout), .top_din(top_din), .we(m_we),
        .fastram_ce(fast_ce), .rom_ce(rom_ce), .slow_ddr(slow_ddr), .slow_ddr_we(slow_ddr_we), .refresh_skip(refresh_skip), .iwm_sel(iwm_sel),
        .adbrom_we(ar_we), .adbrom_addr(ar_a), .adbrom_data(ar_d),
        .rom_select(m_ctrl[6]), .ps2_key(ps2_key), .ps2_mouse(ps2_mouse), .selftest_override(1'b0),
        .boot_skip(m_ctrl[7]), .slow_1m(m_cfg0[2:0] == 3'd5), .host_speed(m_cfg0[2:0] == 3'd5 ? 3'd0 : m_cfg0[2:0]), .accel_capable(1'b1), .zip_regs_en(m_cfg0[4]),
        .osd_spkr_delay(m_cfg2[0]), .osd_pdl_delay(m_cfg2[1]), .osd_ctr_delay(m_cfg2[2]), .osd_cps_follow(m_cfg2[3]), .osd_irq_delay(m_cfg2[4]),
        .osd_twgs_gfx(1'b0), .osd_twgs_snd(1'b0), .twgs_present(1'b0),
        .accel_cfg_speed(), .accel_spkr_delay(), .accel_pdl_delay(), .accel_ctr_delay(), .accel_cps_follow(), .accel_irq_delay(), .accel_twgs_gfx(), .accel_twgs_snd(),
        .nv_addr({1'b0, nv_a}), .nv_wr(nv_we), .nv_din(nv_d), .nv_dout(nv_q), .nv_dirty_stb(nv_dirty),
        .accel_active(), .mem_stall(mem_stall), .dbg_hdd_dma(), .floppy_wp(1'b1),
        .joystick_0(joy_0), .joystick_1(joy_1), .joystick_l_analog_0(16'd0), .joystick_l_analog_1(16'd0),
        .paddle_0(8'd0), .paddle_1(8'd0), .paddle_2(8'd0), .paddle_3(8'd0), .paddle_2p_mode(m_cfg2[5]),
        .HDD_SECTOR(hd_sector), .HDD_READ(hd_rd), .HDD_WRITE(hd_wr), .HDD_MOUNTED(hd_mnt), .img_readonly(hd_ro), .img_size(hd_size),
        .HDD_RAM_ADDR(hd_a), .HDD_RAM_DI(hd_di), .HDD_RAM_DO(hd_do), .HDD_RAM_WE(hd_we), .HDD_ACK(hd_ack),
        .WOZ_TRACK3(t3), .WOZ_TRACK3_BIT_ADDR(a3), .WOZ_TRACK3_STABLE_SIDE(), .WOZ_TRACK3_BIT_DATA(tdata), .WOZ_TRACK3_BIT_COUNT({15'd0, tcount[50:34]}),
        .WOZ_TRACK3_READY(tvalid[2]), .WOZ_TRACK3_DATA_VALID(tvalid[2]), .WOZ_TRACK3_LOAD_COMPLETE(tloaded[2]), .WOZ_TRACK3_IS_FLUX(1'b0), .WOZ_TRACK3_FLUX_SIZE(32'd0),
        .WOZ_TRACK3_FLUX_TOTAL_TICKS(32'd0), .WOZ_TRACK3_WP(fwp[2]), .WOZ_TRACK3_SYNC(1'b0), .WOZ_TRACK3_EASY(1'b0),
        .WOZ_TRACK3_BIT_DATA_IN(wb3), .WOZ_TRACK3_BIT_WE(w3), .WOZ_TRACK3_BIT_WR_ADDR(wa3),
        .WOZ_TRACK4(t4), .WOZ_TRACK4_BIT_ADDR(a4), .WOZ_TRACK4_STABLE_SIDE(), .WOZ_TRACK4_BIT_DATA(tdata), .WOZ_TRACK4_BIT_COUNT({15'd0, tcount[67:51]}),
        .WOZ_TRACK4_READY(tvalid[3]), .WOZ_TRACK4_DATA_VALID(tvalid[3]), .WOZ_TRACK4_LOAD_COMPLETE(tloaded[3]), .WOZ_TRACK4_IS_FLUX(1'b0), .WOZ_TRACK4_FLUX_SIZE(32'd0),
        .WOZ_TRACK4_FLUX_TOTAL_TICKS(32'd0), .WOZ_TRACK4_WP(fwp[3]), .WOZ_TRACK4_SYNC(1'b0), .WOZ_TRACK4_EASY(1'b0),
        .WOZ_TRACK4_BIT_DATA_IN(wb4), .WOZ_TRACK4_BIT_WE(w4), .WOZ_TRACK4_BIT_WR_ADDR(wa4),
        .WOZ_TRACK1(t1x), .WOZ_TRACK1_QTRACK(q1), .WOZ_TRACK1_DATA_VALID(tvalid[0]), .WOZ_TRACK1_BIT_ADDR(a1), .WOZ_TRACK1_BIT_DATA(tdata), .WOZ_TRACK1_BIT_COUNT({15'd0, tcount[16:0]}),
        .WOZ_TRACK1_LOAD_COMPLETE(tloaded[0]), .WOZ_TRACK1_IS_FLUX(1'b0), .WOZ_525_BIT_TIMING(fbt[7:0]), .WOZ_TRACK1_FLUX_SIZE(32'd0), .WOZ_TRACK1_FLUX_TOTAL_TICKS(32'd0),
        .WOZ_TRACK1_WP(fwp[0]), .WOZ_TRACK1_SYNC(1'b0), .WOZ_TRACK1_BIT_DATA_IN(wb1), .WOZ_TRACK1_BIT_WE(w1), .WOZ_TRACK1_BIT_WR_ADDR(wa1),
        .WOZ_TRACK2(t2x), .WOZ_TRACK2_QTRACK(q2t), .WOZ_TRACK2_DATA_VALID(tvalid[1]), .WOZ_TRACK2_BIT_ADDR(a2), .WOZ_TRACK2_BIT_DATA(tdata), .WOZ_TRACK2_BIT_COUNT({15'd0, tcount[33:17]}),
        .WOZ_TRACK2_LOAD_COMPLETE(tloaded[1]), .WOZ_TRACK2_IS_FLUX(1'b0), .WOZ_525_2_BIT_TIMING(fbt[15:8]), .WOZ_TRACK2_FLUX_SIZE(32'd0), .WOZ_TRACK2_FLUX_TOTAL_TICKS(32'd0),
        .WOZ_TRACK2_WP(fwp[1]), .WOZ_TRACK2_SYNC(1'b0), .WOZ_TRACK2_BIT_DATA_IN(wb2), .WOZ_TRACK2_BIT_WE(w2), .WOZ_TRACK2_BIT_WR_ADDR(wa2),
        .DISK_READY(disk), .UART_TXD(), .UART_RXD(1'b1), .UART_RTS(), .UART_CTS(1'b0), .UART_DTR(), .UART_DSR(1'b0), .serial_port_printer(1'b0), .ssc_enable(1'b0), .ssc_turbo(1'b0),
        .modem_enable(1'b0), .modem_listen_enable(1'b0), .modem_auto_answer(1'b0), .hps_uart_mode(8'd0), .hps_uart_speed(32'd0),
        .audio_mode(m_cfg0[7:6]), .monitor_type(m_cfg1[5:3]), .phasor_mode(2'd0), .phasor_slot_sel(1'b0), .phasor_vol(2'd0), .ram_banks(ram_banks),
        .midi_mode(3'd0), .midi_tx(), .midi_rx(1'b1), .adc_data(8'h80), .serial_loopback(1'b0),
        .floppy_motor_on(mo1), .floppy525_2_motor_on(mo2), .floppy35_motor_on(mo3), .floppy35_2_motor_on(mo4), .drive35_eject_req(ej1), .drive35_2_eject_req(ej2),
        .keyboard_reset(kb_reset), .keyboard_cold_reset(kb_cold), .capslock(), .cache_disable(),
        .uth_slot(3'd0), .uth_ddr_busy(1'b1), .uth_ddr_burstcnt(), .uth_ddr_addr(), .uth_ddr_dout(64'd0), .uth_ddr_dout_ready(1'b0), .uth_ddr_rd(), .uth_ddr_din(), .uth_ddr_be(), .uth_ddr_we()
    );
    always @(posedge clk14) if (phi2) st_pc <= top_addr;

    // ------------------------------------------------------------------ memory
    wire [23:0] ma = (rom_ce & ~m_we) ? (m_ctrl[6] ? {7'b1000010, rom_bank[0], top_addr[15:0]} : {6'b100000, rom_bank, top_addr[15:0]})
                   : slow_ddr ? {7'b1000011, top_addr[16:0]} : {1'b0, top_addr[22:0]};
    wire m_rd = ~m_we & (fast_ce | rom_ce | slow_ddr);
    wire m_wr = m_we & (fast_ce | slow_ddr_we);
    wire mstall;
    reg  pz = 1'b0;                                         // paused: taken in a read, kept until the request is gone
    assign mem_stall = mstall | (pz & m_rd);
    assign paused = pz;
    always @(posedge clk14) pz <= ~reset & mhold & (pz | m_rd);
    wire [31:0] wq_q; wire wq_empty, wq_pop, f_tgl, f_first, f_done1, f_done2; wire [19:0] f_line; wire [127:0] f_data1, f_data2;
    gs_mem mem (.clk(clk14), .clk_n(clk14n), .clk28(clk28), .flush(hold), .a(ma), .rd(m_rd), .wr(m_wr), .commit(phi2 & ~mem_stall), .wd(top_dout), .q(top_din), .stall(mstall),
        .refresh_skip(refresh_skip), .idle(mem_idle), .ui_clk(ui_clk), .wq_q(wq_q), .wq_empty(wq_empty), .wq_pop(wq_pop), .f_tgl(f_tgl), .f_line(f_line), .f_first(f_first),
        .f_done1(f_done1), .f_done2(f_done2), .f_data1(f_data1), .f_data2(f_data2), .n_miss(n_miss));
    wire x_tgl, x_we, x_done; wire [21:0] x_line; wire [15:0] x_wmask; wire [127:0] x_wdata, x_rdata;
    gs_ddr #(.BASE_W(27'h0800000)) ddr (.ui_clk(ui_clk), .ui_rst(ui_rst), .wq_q(wq_q), .wq_empty(wq_empty), .wq_pop(wq_pop), .f_tgl(f_tgl), .f_line(f_line), .f_first(f_first),
        .f_done1(f_done1), .f_done2(f_done2), .f_data1(f_data1), .f_data2(f_data2), .x_tgl(x_tgl), .x_line(x_line), .x_we(x_we), .x_wmask(x_wmask), .x_wdata(x_wdata), .x_done(x_done), .x_rdata(x_rdata),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid));

    // ------------------------------------------------------------------ disks
    // 5.25": the head model rests two quarter tracks above the WOZ map's numbers (upstream Apple-IIgs.sv, woz_track1_id)
    wire [7:0]  id1 = (q1 >= 9'd2) ? q1[7:0] - 8'd2 : 8'd0, id2 = (q2t >= 9'd2) ? q2t[7:0] - 8'd2 : 8'd0;
    wire        tr, tw, td, hr, hw, hd; wire [21:0] tl, hl; wire [3:0] tix, b_ix; wire [7:0] tby, bby; wire t_v, h_v; wire trk_busy, hd_active;
    gs_trk trk (.clk(clk14), .rst(por), .mounted(disk), .sel({iwm_sel[1], iwm_sel[0]}), .id4({t4, t3, id2, id1}), .addr4({a4, a3, a2, a1}), .count4(tcount), .valid4(tvalid), .loaded4(tloaded),
        .data(tdata), .we4({w4, w3, w2, w1}), .waddr4({wa4, wa3, wa2, wa1}), .wdata4({wb4, wb3, wb2, wb1}), .dq_tgl(dq_tgl), .dq_idx(dq_idx), .dq_byte(dq_byte), .dq_done(dq_done), .wr_seq(fwseq),
        .busy(trk_busy), .x_req(tr), .x_we(tw), .x_line(tl), .x_ix(tix), .x_byte(tby), .x_done(td), .b_v(t_v), .b_ix(b_ix), .b(bby));
    gs_hdd hdd_if (.clk(clk14), .rst(reset), .present(hpresent), .ro(hro), .ev(hev), .sectors(hsectors), .img_mounted(hd_mnt), .img_readonly(hd_ro), .img_size(hd_size), .sector(hd_sector), .sd_rd(hd_rd), .sd_wr(hd_wr),
        .sd_ack(hd_ack), .ram_addr(hd_a), .ram_di(hd_di), .ram_we(hd_we), .ram_do(hd_do), .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_tag(mb_tag), .mb_lba(mb_lba), .mb_ack(mb_ack),
        .active(hd_active), .x_req(hr), .x_we(hw), .x_line(hl), .x_done(hd), .b_v(h_v), .b_ix(b_ix), .b(bby));
    gs_aux aux (.clk(clk14), .clk28(clk28), .t_req(tr), .t_we(tw), .t_line(tl), .t_ix(tix), .t_byte(tby), .t_done(td), .t_v(t_v), .h_req(hr), .h_we(hw), .h_line(hl), .h_byte(hd_do), .h_done(hd), .h_v(h_v), .b_ix(b_ix), .b(bby),
        .x_tgl(x_tgl), .x_line(x_line), .x_we(x_we), .x_wmask(x_wmask), .x_wdata(x_wdata), .x_done(x_done), .x_rdata(x_rdata));

    // ------------------------------------------------------------------ picture
    wire quiet;
    gs_pixw pixw (.clk(clk28), .ce(ce_pix), .rgb({R, G, B}), .hb(hb), .vb(vb), .shr(shrg), .exact(m_cfg1[6]), .quiet(quiet), .latest(fb_latest), .seq(fb_seq), .overruns(fb_over),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren));

    // ------------------------------------------------------------------ sound: clk14 -> mclk, one sample per host audio frame (48 kHz)
    reg [31:0] au_h = 32'd0; reg [3:0] au_t = 4'd0;
    always @(posedge clk14) begin au_t <= au_t + 4'd1; if (au_t == 4'd0) au_h <= {au_l, au_r}; end
    (* ASYNC_REG = "TRUE" *) reg [31:0] a_a = 32'd0, a_b = 32'd0; reg [31:0] a_q = 32'd0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] mh_s = 2'b11;
    always @(posedge mclk) begin
        a_a <= au_h; a_b <= a_a; if (a_a == a_b) a_q <= a_b;
        mh_s <= {mh_s[0], mhold | reset};
        if (audio_sample_en) begin audio_l <= mh_s[1] ? 24'sd0 : {a_q[31:16], 8'd0}; audio_r <= mh_s[1] ? 24'sd0 : {a_q[15:0], 8'd0}; end
    end

    // ------------------------------------------------------------------ state for the host, the idle raster (rix notes/large-core-60hz-menu-recipe.md)
    (* ASYNC_REG = "TRUE" *) reg [1:0] hd_s = 2'b00, rn_s = 2'b00, v60_s = 2'b11;
    reg hd_m = 1'b0, rn_m = 1'b0;
    always @(posedge clk14) begin hd_m <= mhold & (pz | reset) & mem_idle; rn_m <= ~reset; end
    always @(posedge sys_clk) begin hd_s <= {hd_s[0], hd_m}; rn_s <= {rn_s[0], rn_m}; end
    assign halted = hd_s[1];
    assign running = rn_s[1];
    // one dot = 4 sys_clk; 60 Hz: 501 x 263 = 59.82 Hz, 50 Hz: 504 x 312 = 50.12 Hz; fewer than 288 lines make the host's A/V port and menu run at 60 Hz
    reg [1:0] dph = 2'd0; reg [9:0] dx = 10'd0, dy = 10'd0;
    always @(posedge sys_clk) begin
        v60_s <= {v60_s[0], v60_c};
        dph <= dph + 2'd1;
        if (dph == 2'd3) begin
            if (dx == (v60_s[1] ? 10'd500 : 10'd503)) begin dx <= 10'd0; dy <= (dy >= (v60_s[1] ? 10'd262 : 10'd311)) ? 10'd0 : dy + 10'd1; end
            else dx <= dx + 10'd1;
        end
    end
    assign pix_x = dx;
    assign pix_y = dy[8:0];
    assign av_v60 = v60_s[1];
endmodule
