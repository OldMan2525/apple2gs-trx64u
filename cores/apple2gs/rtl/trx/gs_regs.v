// gs_regs: the register block the application sees at its core window (cw_*, cpu_clk), shape of cores/x16/rtl/trx/x16_regs.v, and its crossing into the machine's
// clock (clk_m = 14.318 MHz). Quasi-static words cross as "two samples agree"; events cross as a toggle with stable data. Status comes back the same way.
//   000-003 ID R "A2GS"      00C FEAT R b0 = 1: the disk size registers count 512 byte sectors
//   0A0 CTRL RW  b0 reset hold (1 after reset), b1 cold (the reset is a power on: the ROM does its whole start), b3 pause (reads back: really held), b4 run (a ROM is in), b5 warm reset while 1, b6 the ROM is a ROM 01 (0 = ROM 03)
//   0A1 CFG0 RW  b2:0 speed (0 = 2.8, 1 = 3.6, 2 = 4.8, 3 = 7.2, 4 = 14.3 MHz, 5 = 1.0), b4 ZipGS registers visible, b7:6 sound (0 auto, 1 stereo card, 2 mono)
//   0A2 CFG1 RW  b2:0 fast RAM (0 = 8 MB, 1 = 4 MB, 2 = 1.25 MB, 3 = 1 MB, 4 = 256 KB), b5:3 monitor (0 RGB, 1 composite, 2 white, 3 green, 4 amber), b6 Apple II dots 1:1, b7 swap the joystick ports
//   0A3 VID RW   b0 60 Hz raster for the host's A/V port and menu (own register, not bound to a setting: rix notes/large-core-60hz-menu-recipe.md); reset 1
//   0A4 CFG2 RW  accelerator slow-downs b0 speaker, b1 paddles, b2 counter, b3 CPS follow, b4 interrupts; b5 two-paddle games; reset 0x17
//   0B0-0B2 PC R (a sample of the address bus), 0B3 LINE R b0 write queue idle, 0B4-0B7 MISSES R
//   0E0 MOUSE_DX W (right +), 0E1 MOUSE_DY W (down +; commits the pair), 0E2 MOUSE_BTN W (b0 left, b1 right)     0E4 RAWKEY W (HID usage, b7 up) / R b0 = room for 8 more
//   0F4-0F5 PAD1, 0F6-0F7 PAD2 W: the write of the high byte commits
//   100 FDD_MOUNT RW b3:0 = 5.25 #1, 5.25 #2, 3.5 #1, 3.5 #2      101 FDD_WP W      102, 103 FDD_BT RW  bit cell of the 5.25" disks in 125 ns (32; 0 = 32)
//   104-105 FDD_WSEQ R 4 bit write counters     106 FDD_DIRTY W index {drive, track id / 8}: read and clear one byte of the dirty map     107 FDD_DIRTY R the byte
//   108 FDD_STAT R b3:0 motor on, b4 the dirty byte is there, b5 / b6 eject requests of the 3.5" drives (toggles)       10C HDD_RO W b2:0
//   110-113 CLOCK W  local time, seconds since 1970; the write of byte 3 sets the machine's clock
//   120 NV_ADDR W, 121 NV_DATA RW (the 256 bytes of battery RAM; a write takes effect at once, a read shows the byte at NV_ADDR), 122 NV_SEQ R counts the machine's writes
//   124-125 AROM_ADDR W, 126 AROM_DATA W (4 KB image of the ADB controller's ROM; the address steps on)
//   180 / 188 / 190 HDD_MOUNT W b0: every write announces the unit, with 184-186 / 18C-18E / 194-196 HDD_SIZE W sectors, little endian, and HDD_RO as they stand then
//   1A0 MBOX_STATUS R b0 pending, b1 write, b3:2 unit, b7:4 tag      1A4-1A7 MBOX_LBA R      1A8 MBOX_DONE W b7:4 = the tag it answers
// The frame buffer, build and calibration registers (004-00B, 020-027, 0C0-0CB) are in gs_top.v.
`timescale 1ns / 1ps
module gs_regs (
    input  wire        clk,                 // cpu_clk
    input  wire        we, re,
    input  wire [16:0] addr,
    input  wire [7:0]  wdata,
    output wire [7:0]  rdata,
    output wire        ack,
    output wire        v60,                 // cpu_clk level
    input  wire        clk_m,
    output wire [7:0]  m_ctrl, m_cfg0, m_cfg1, m_cfg2,
    output wire [15:0] m_pad1, m_pad2,
    output reg         m_ms_stb = 1'b0,
    output reg  [7:0]  m_ms_dx = 8'd0, m_ms_dy = 8'd0,
    output wire [1:0]  m_ms_btn,
    output reg         m_rk_stb = 1'b0,
    output reg  [7:0]  m_rk = 8'd0,
    input  wire        m_rk_room,
    output wire [3:0]  m_fmount, m_fwp,
    output wire [15:0] m_fbt,
    input  wire [15:0] m_fwseq,
    output reg         m_dq_tgl = 1'b0,
    output reg  [6:0]  m_dq_idx = 7'd0,
    input  wire [7:0]  m_dq_byte,
    input  wire        m_dq_done,
    input  wire [3:0]  m_motor,
    input  wire [1:0]  m_eject,             // one clock each
    output wire [2:0]  m_hpresent, m_hro,       // stand still from m_hev on (written before the mount bit, or with it)
    output reg  [2:0]  m_hev = 3'd0,            // one clock: the application has written unit u's mount register
    output wire [71:0] m_hsectors,              // 24 bits a unit: 8 GB
    output reg  [31:0] m_time = 32'd0,
    output reg         m_nv_we = 1'b0,
    output reg  [7:0]  m_nv_a = 8'd0, m_nv_d = 8'd0,
    input  wire [7:0]  m_nv_q,
    input  wire        m_nv_dirty,          // one clock
    output reg         m_ar_we = 1'b0,
    output reg  [11:0] m_ar_a = 12'd0,
    output reg  [7:0]  m_ar_d = 8'd0,
    input  wire        mb_pend, mb_wr,
    input  wire [1:0]  mb_unit,
    input  wire [3:0]  mb_tag,
    input  wire [31:0] mb_lba,
    output reg         mb_ack = 1'b0,
    input  wire [23:0] st_pc,
    input  wire [31:0] st_miss,
    input  wire        st_idle, st_paused
);
    wire sel = !addr[16] && addr[15:12] == 4'h0;
    wire [11:0] off = addr[11:0];
    reg [7:0]  ctrl = 8'h01, cfg0 = 8'h10, cfg1 = 8'h00, cfg2 = 8'h17; reg vid = 1'b1;
    reg [7:0]  dxs = 8'd0, dx = 8'd0, dy = 8'd0; reg [1:0] btn = 2'd0; reg mtgl = 1'b0;
    reg [7:0]  rk = 8'd0; reg rktgl = 1'b0;
    reg [15:0] p1 = 16'd0, p2 = 16'd0; reg [7:0] s1 = 8'd0, s2 = 8'd0;
    reg [3:0]  fm = 4'd0, fwp = 4'd0; reg [15:0] fbt = 16'h2020;
    reg [6:0]  dqi = 7'd0; reg dqtgl = 1'b0;
    reg [2:0]  hro = 3'd0, hm = 3'd0; reg [71:0] hs = 72'd0; reg [2:0] hev = 3'd0;
    reg [31:0] tm = 32'd0; reg tmtgl = 1'b0;
    reg [7:0]  nva = 8'd0, nvd = 8'd0; reg nvtgl = 1'b0;
    reg [11:0] ara = 12'd0, arw = 12'd0; reg [7:0] ard = 8'd0; reg artgl = 1'b0;
    reg [3:0]  dt = 4'd0; reg dntgl = 1'b0;
    always @(posedge clk) if (we && sel) begin
        case (off)
            12'h0A0: ctrl <= wdata;
            12'h0A1: cfg0 <= wdata;
            12'h0A2: cfg1 <= wdata;
            12'h0A3: vid <= wdata[0];
            12'h0A4: cfg2 <= wdata;
            12'h0E0: dxs <= wdata;
            12'h0E1: begin dx <= dxs; dy <= wdata; mtgl <= ~mtgl; end
            12'h0E2: btn <= wdata[1:0];
            12'h0E4: begin rk <= wdata; rktgl <= ~rktgl; end
            12'h0F4: s1 <= wdata;
            12'h0F5: p1 <= {wdata, s1};
            12'h0F6: s2 <= wdata;
            12'h0F7: p2 <= {wdata, s2};
            12'h100: fm <= wdata[3:0];
            12'h101: fwp <= wdata[3:0];
            12'h102: fbt[7:0] <= wdata;
            12'h103: fbt[15:8] <= wdata;
            12'h106: begin dqi <= wdata[6:0]; dqtgl <= ~dqtgl; end
            12'h10C: hro <= wdata[2:0];
            12'h110: tm[7:0] <= wdata;
            12'h111: tm[15:8] <= wdata;
            12'h112: tm[23:16] <= wdata;
            12'h113: begin tm[31:24] <= wdata; tmtgl <= ~tmtgl; end
            12'h120: nva <= wdata;
            12'h121: begin nvd <= wdata; nvtgl <= ~nvtgl; end
            12'h124: ara[7:0] <= wdata;
            12'h125: ara[11:8] <= wdata[3:0];
            12'h126: begin ard <= wdata; arw <= ara; ara <= ara + 12'd1; artgl <= ~artgl; end
            12'h180: begin hm[0] <= wdata[0]; hev[0] <= ~hev[0]; end
            12'h184: hs[7:0] <= wdata;
            12'h185: hs[15:8] <= wdata;
            12'h186: hs[23:16] <= wdata;
            12'h188: begin hm[1] <= wdata[0]; hev[1] <= ~hev[1]; end
            12'h18C: hs[31:24] <= wdata;
            12'h18D: hs[39:32] <= wdata;
            12'h18E: hs[47:40] <= wdata;
            12'h190: begin hm[2] <= wdata[0]; hev[2] <= ~hev[2]; end
            12'h194: hs[55:48] <= wdata;
            12'h195: hs[63:56] <= wdata;
            12'h196: hs[71:64] <= wdata;
            12'h1A8: begin dt <= wdata[7:4]; dntgl <= ~dntgl; end
            default: ;
        endcase
    end
    assign v60 = vid;

    // ------------------------------------------------------------------ cpu_clk -> clk_m: levels
    localparam integer XW = 32 + 32 + 2 + 4 + 4 + 16;
    (* ASYNC_REG = "TRUE" *) reg [XW-1:0] x_a = {XW{1'b0}}, x_b = {XW{1'b0}};
    reg [XW-1:0] x_c = {XW{1'b0}}, x_v = {{(XW-32){1'b0}}, 32'h17001001};
    always @(posedge clk_m) begin
        x_a <= {fbt, fwp, fm, btn, p2, p1, cfg2, cfg1, cfg0, ctrl}; x_b <= x_a; x_c <= x_b;
        if (x_b == x_c) x_v <= x_b;
    end
    assign m_hsectors = hs; assign m_hro = hro; assign m_hpresent = hm;
    assign {m_fbt, m_fwp, m_fmount, m_ms_btn, m_pad2, m_pad1, m_cfg2, m_cfg1, m_cfg0, m_ctrl} = x_v;
    // events: a toggle through three flops, the data beside it stands still meanwhile (the application's writes are microseconds apart)
    (* ASYNC_REG = "TRUE" *) reg [9:0] e_a = 10'd0, e_b = 10'd0; reg [9:0] e_c = 10'd0;
    wire [9:0] ev = e_b ^ e_c;
    (* ASYNC_REG = "TRUE" *) reg [7:0] na_a = 8'd0, na_b = 8'd0; reg [7:0] nva_v = 8'd0;
    always @(posedge clk_m) begin
        m_hev <= ev[9:7];
        e_a <= {hev, dntgl, artgl, nvtgl, tmtgl, dqtgl, rktgl, mtgl}; e_b <= e_a; e_c <= e_b;
        m_ms_stb <= ev[0]; if (ev[0]) begin m_ms_dx <= dx; m_ms_dy <= dy; end
        m_rk_stb <= ev[1]; if (ev[1]) m_rk <= rk;
        if (ev[2]) begin m_dq_idx <= dqi; m_dq_tgl <= ~m_dq_tgl; end
        if (ev[3]) m_time <= tm;
        m_nv_we <= ev[4]; if (ev[4]) m_nv_d <= nvd;
        m_nv_a <= nva_v;
        m_ar_we <= ev[5]; if (ev[5]) begin m_ar_a <= arw; m_ar_d <= ard; end
        mb_ack <= ev[6] & mb_pend & (dt == mb_tag);                     // compared here, with the live request
    end
    always @(posedge clk_m) begin na_a <= nva; na_b <= na_a; if (na_a == na_b) nva_v <= na_b; end

    // ------------------------------------------------------------------ clk_m -> cpu_clk: status
    reg [7:0] nvseq = 8'd0; reg [1:0] ej = 2'd0;
    always @(posedge clk_m) begin if (m_nv_dirty) nvseq <= nvseq + 8'd1; ej <= ej ^ m_eject; end
    localparam integer YW = 40 + 8 + 8 + 2 + 4 + 1 + 8 + 16 + 3;
    (* ASYNC_REG = "TRUE" *) reg [YW-1:0] y_a = {YW{1'b0}}, y_b = {YW{1'b0}};
    reg [YW-1:0] y_c = {YW{1'b0}}, y_v = {YW{1'b0}};
    always @(posedge clk) begin
        y_a <= {mb_lba, mb_tag, mb_unit, mb_wr, mb_pend, m_nv_q, nvseq, ej, m_motor, m_dq_done, m_dq_byte, m_fwseq, m_rk_room, st_paused, st_idle}; y_b <= y_a; y_c <= y_b;
        if (y_b == y_c) y_v <= y_b;
    end
    wire [31:0] v_lba; wire [3:0] v_tag; wire [1:0] v_unit; wire v_wr, v_pend; wire [7:0] v_nvq, v_nvseq; wire [1:0] v_ej; wire [3:0] v_motor; wire v_dqd; wire [7:0] v_dqb;
    wire [15:0] v_ws; wire v_room, v_paused, v_idle;
    assign {v_lba, v_tag, v_unit, v_wr, v_pend, v_nvq, v_nvseq, v_ej, v_motor, v_dqd, v_dqb, v_ws, v_room, v_paused, v_idle} = y_v;
    // the two counters that never stand still: sampled on their own, read from a snapshot taken with byte 0
    reg [55:0] z_a = 56'd0, z_b = 56'd0, z_v = 56'd0, snap = 56'd0;
    always @(posedge clk) begin z_a <= {st_miss, st_pc}; z_b <= z_a; if (z_a == z_b) z_v <= z_b; end
    // the dirty byte is there when the machine's side has answered the last index
    wire dq_there = v_dqd == dqtgl;

    reg [7:0] q = 8'd0; reg ack_r = 1'b0;
    always @(posedge clk) begin
        ack_r <= re | we;
        if (re) q <= 8'd0;
        if (re && sel) begin
            case (off)
                12'h000: q <= "A";
                12'h001: q <= "2";
                12'h002: q <= "G";
                12'h003: q <= "S";
                12'h00C: q <= 8'h01;
                12'h0A0: q <= {ctrl[7:4], v_paused, ctrl[2:0]};
                12'h0A1: q <= cfg0;
                12'h0A2: q <= cfg1;
                12'h0A3: q <= {7'd0, vid};
                12'h0A4: q <= cfg2;
                12'h0B0: begin q <= z_v[7:0]; snap <= z_v; end
                12'h0B1: q <= snap[15:8];
                12'h0B2: q <= snap[23:16];
                12'h0B3: q <= {7'd0, v_idle};
                12'h0B4: begin q <= z_v[31:24]; snap <= z_v; end
                12'h0B5: q <= snap[39:32];
                12'h0B6: q <= snap[47:40];
                12'h0B7: q <= snap[55:48];
                12'h0E4: q <= {7'd0, v_room};
                12'h100: q <= {4'd0, fm};
                12'h102: q <= fbt[7:0];
                12'h103: q <= fbt[15:8];
                12'h104: q <= v_ws[7:0];
                12'h105: q <= v_ws[15:8];
                12'h107: q <= v_dqb;
                12'h108: q <= {1'b0, v_ej, dq_there, v_motor};
                12'h121: q <= v_nvq;
                12'h122: q <= v_nvseq;
                12'h1A0: q <= {v_tag, v_unit, v_wr, v_pend};
                12'h1A4: q <= v_lba[7:0];
                12'h1A5: q <= v_lba[15:8];
                12'h1A6: q <= v_lba[23:16];
                12'h1A7: q <= v_lba[31:24];
                default: ;
            endcase
        end
    end
    assign rdata = q; assign ack = ack_r;
endmodule
