#!/usr/bin/env python3
"""Derives the Apple IIgs LARGE-core glue from the fork's SNES large core (as cores/x16/tools/gen_mono.py of the Commander X16 core).

  python3 -I cores/apple2gs/tools/gen_mono.py --ref <MultiCore checkout at v0.3.7> [--boot <checkout with host/bootrom_core_pkg.vhd>] [--check]

v0.3.8 has no cores/snes any more (it moved to trx64-mc/nintendo), so the source is the tag v0.3.7, the last one with it. Written, inside cores/apple2gs:
  mono/host/                 this core's own copy of the host files = the SNES copy, unchanged but for bootrom_pkg.vhd = host/bootrom_core_pkg.vhd (a core's boot ROM, MultiCore #392)
  mono/stubs/overlay_stub.v  the menu overlay stub (3.5 RAMB36 saved; the app draws on the pixel layer), from cores/c64scpu
  mono/build_mono.tcl, build.sh, avid_pins.xdc     the flat flow
  layer2_apple2gs.v          layer2_snes.v with gs_top in place of snes_core; drive, IEC, cartridge slot, SID sockets, tape and paddles stay tied off
Every edit must match EXACTLY once or the script stops. --check regenerates into a temporary folder and compares."""
import argparse, filecmp, hashlib, os, re, shutil, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CORE = os.path.normpath(os.path.join(HERE, ".."))
ID = "apple2gs"


def die(m):
    sys.exit("gen_mono: " + m)


def rd(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def wr(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        f.write(t)


def sub1(t, pat, rep, what):
    new, n = re.subn(pat, lambda m: rep, t, flags=re.S)
    if n != 1:
        die("%s: the pattern matches %d times, not once" % (what, n))
    return new


INST = """    wire n_running, n_halted;
    wire [3:0] gs_leds;                                 // floppy motors: 5.25" 1, 2, 3.5" 1, 2
    gs_top gs (
        .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .cpu_rst(cpu_rst), .mclk(mclk), .ui_clk(ui_clk), .ui_rst(ui_rst),
        .reset_req(core_reset_req), .halt_req(c64_halt_req | mc_halt_s[1] | machine_ctl[1]), .halted(n_halted), .running(n_running),
        .c64_keys(c64_keys), .joy1(c64_joy1), .joy2(c64_joy2), .pix_x(pix_x), .pix_y(pix_y), .av_v60(av_v60),
        .audio_sample_en(audio_sample_en), .audio_l(audio_l), .audio_r(audio_r),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(cw_ack),
        .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata), .build(usr_access), .ddr_cal(ddr_cal), .j_rdata(trx_j_rdata), .drive_leds(gs_leds),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren),
        .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid));
    assign c64_halted = n_halted;
    assign c64_leds = {3'b000, |gs_leds, n_running};
    assign pix_color = 4'd0;
    assign cw_irq = 1'b0;
    assign trx_j_rvalid = 1'b1;
"""


def edit_l2(t):
    t = sub1(t, r"\A.*?(?=`timescale)",
             "// The Apple IIgs (cores/apple2gs/rtl/trx/gs_top.v) as the layer-2 module of a LARGE core. Derived from cores/snes/layer2_snes.v (MultiCore v0.3.7) by\n"
             "// cores/apple2gs/tools/gen_mono.py: the same ports, gs_top in place of snes_core; everything the machine has no use for is tied idle as there.\n", "layer 2 header")
    t = sub1(t, r"module layer2_snes #\(", "module layer2_%s #(" % ID, "module name")
    t = sub1(t, r"    wire n_running, n_halted;\n    snes_core #\(\.ID_TRX2\(0\)\) snes \(.*?\.c_rd_valid\(c_rd_valid\)\);\n    assign c64_halted = n_halted;\n    assign c64_leds = \{4'b0000, n_running\};\n",
             INST, "snes_core instance")
    return t


def check_l2(t):
    outs = re.findall(r"^\s*output\s+wire\s+(?:signed\s+)?(?:\[[^\]]*\]\s+)?(\w+)", t, re.M)
    body = t[t.index(");\n", t.index("module layer2_" + ID)):]
    bad = []
    for o in outs:
        n = len(re.findall(r"assign\s+%s\b" % o, body)) + len(re.findall(r"\.\w+\(%s(?:\[[^\]]*\])?\)" % o, body))
        if n != 1:
            bad.append((o, n))
    if bad:
        die("layer 2: outputs not driven exactly once: %s" % bad)


def edit_tcl(t):
    t = sub1(t, r"\A.*?(?=set part xc7a50tfgg484-1)",
             "# The Apple IIgs as a LARGE core: one full bitstream of the XC7A50T. Derived from cores/snes/mono/build_mono.tcl (MultiCore v0.3.7) by cores/apple2gs/tools/gen_mono.py: the\n"
             "# host top (mono/host/top.v, unchanged) and layer2_apple2gs (as the module \"layer2\" that top.v instantiates) in ONE design. Vivado's working directory is host/.\n"
             "# Environment (all optional): TRX_BUILD output directory under host/; TRX_STOP synth | place | route (default route = also writes the bitstream); TRX_FEATURES host blocks\n"
             "#   (default jtag); TRX_DEFS extra Verilog defines; TRX_STUB host modules replaced by a stub with the same ports (cores/apple2gs/mono/stubs).\n"
             "# The host files are this core's OWN COPY in cores/apple2gs/mono/host ($hd; mono/host/FROM). Where a comment below says host/X, it means mono/host/X.\n", "tcl header")
    t = sub1(t, r"set hd     \.\./cores/snes/mono/host\nset snes   \.\./cores/snes\n", "set hd     ../cores/apple2gs/mono/host\nset gs     ../cores/apple2gs\n", "tcl folders")
    t = sub1(t, r"read_verilog \[list \$hd/top\.v ", "set host_v [list $hd/top.v ", "tcl host list")
    t = sub1(t, r"\$hd/dfx_decouple\.v\]\nread_vhdl -library work \$gvhdl\n",
             "$hd/dfx_decouple.v]\nif {[info exists ::env(TRX_STUB)]} {\n  foreach m $::env(TRX_STUB) {\n    set k [lsearch -exact $host_v $hd/$m.v]\n"
             "    if {$k < 0} { error \"TRX_STUB: no host file $m.v\" }\n    set host_v [lreplace $host_v $k $k $gs/mono/stubs/${m}_stub.v]\n"
             "    puts \"=== apple2gs mono: host block $m stubbed\"\n  }\n}\nread_verilog $host_v\nread_vhdl -library work $gvhdl\n", "tcl stubs")
    t = sub1(t, r"# layer 2: the machine as tools/snes_gen\.py makes it.*?\nset fh \[open \$snes/layer2_snes\.v\]",
             "# layer 2: the machine (core_sources.tcl); layer2_apple2gs.v becomes the module \"layer2\"\nset gs_out $bdir\nsource $gs/core_sources.tcl\ngs_read\nset fh [open $gs/layer2_apple2gs.v]", "tcl layer 2")
    t = sub1(t, r"set n \[regsub \{module layer2_snes \} \$txt \{module layer2 \} txt\]\nif \{\$n != 1\} \{ error \"layer2_snes\.v: 'module layer2_snes ' not found exactly once\" \}\n",
             "set n [regsub {module layer2_apple2gs } $txt {module layer2 } txt]\nif {$n != 1} { error \"layer2_apple2gs.v: 'module layer2_apple2gs ' not found exactly once\" }\n", "tcl module name")
    t = sub1(t, r"read_verilog \[concat \[list \$snes/gen/snes\.v\] \[lsort \[glob \$snes/trx/\*\.v\]\] \[list \$bdir/layer2_mono\.v\]\]\n", "read_verilog $bdir/layer2_mono.v\n", "tcl layer 2 read")
    t = sub1(t, r"# the machine's multicycle paths \(cells exist after synthesis\)[^\n]*\nsource \$snes/core_timing\.tcl\n", "", "tcl core_timing")
    t = sub1(t, r"read_xdc \.\./cores/snes/mono/avid_pins\.xdc", "read_xdc $gs/mono/gs_clocks.xdc             ;# the machine's PLL is asynchronous to the host's clocks\nread_xdc $gs/mono/avid_pins.xdc", "tcl avid_pins")
    t = sub1(t, r"read_verilog \[list \$common/av_port\.v\]", "read_verilog [list $hd/av_port.v]", "tcl av_port")
    t = t.replace("snes_mono.bit", ID + "_mono.bit").replace("T142 mono", ID + " mono")
    if "snes" in t.replace("cores/snes/mono/build_mono.tcl", ""):
        die("build_mono.tcl still names the SNES core: " + [l for l in t.splitlines() if "snes" in l][-1][:120])
    return t


def edit_av(t):
    """A low pass on U and V. The block takes the colour as fast as the pixels change; one of 704 pixels a line is 2 clocks. GS/OS' desktop, columns with a period of 4 pixels = 4.0 MHz,
    beats with the 3.58 MHz carrier at 0.42 MHz: slanted bars that wander over the picture (the user's 1702, 2026-12-27). Two running means over 8 clocks (zeros at 4.1, 8.2 .. MHz, 3 dB
    at 1.3 MHz as SMPTE 170M wants); luma, syncs and burst wait the filter's 9 clocks. The RGB mode is not touched."""
    t = sub1(t, r"// T259 P5 \(D6, D8", "// cores/apple2gs: a copy of cores/common/av_port.v with a low pass on U and V (tools/gen_mono.py, edit_av); the RGB mode is unchanged\n// T259 P5 (D6, D8", "av_port header")
    t = sub1(t, r"    reg \[6:0\] dq = 7'd0, cq = 7'd0, wq = 7'd0;[^\n]*\n    always @\(posedge clk\) begin dq <= \{dq\[5:0\], de1\}; cq <= \{cq\[5:0\], cs1\}; wq <= \{wq\[5:0\], bw1\}; end\n",
             "    reg [15:0] dq = 16'd0, cq = 16'd0, wq = 16'd0;   // [k] = de / cs / burst at t(k + 2); the low pass takes 9 clocks: t6 .. t9 of the notes below are 9 later\n"
             "    always @(posedge clk) begin dq <= {dq[14:0], de1}; cq <= {cq[14:0], cs1}; wq <= {wq[14:0], bw1}; end\n", "av_port delays")
    t = sub1(t, r"always @\(posedge clk\) begin yw5 <= y11\[11:4\]; yw6 <= yw5; yw7 <= yw6; yw8 <= yw7; end\n",
             "reg  [71:0] ywd = 72'd0;                            // luma waits for the low pass\n"
             "    always @(posedge clk) begin yw5 <= y11[11:4]; ywd <= {ywd[63:0], yw5}; yw6 <= ywd[71:64]; yw7 <= yw6; yw8 <= yw7; end\n", "av_port luma")
    t = sub1(t, r"    reg  signed \[7:0\]  ue6 = 8'sd0, ve6 = 8'sd0;\n",
             "    wire signed [7:0]  ul, vl;\n    av_port_lp lpu (.clk(clk), .x(dq[3] ? u5 : 8'sd0), .y(ul));\n    av_port_lp lpv (.clk(clk), .x(dq[3] ? v5 : 8'sd0), .y(vl));\n"
             "    reg  signed [7:0]  ue6 = 8'sd0, ve6 = 8'sd0;\n", "av_port filter")
    t = sub1(t, r"if \(wq\[3\]\) ", "if (wq[12]) ", "av_port burst")
    t = sub1(t, r"else if \(dq\[3\]\) begin ue6 <= u5; ve6 <= v5; end", "else if (dq[12]) begin ue6 <= ul; ve6 <= vl; end", "av_port colour")
    t = sub1(t, r"de8 = dq\[6\], cs8 = cq\[6\]", "de8 = dq[15], cs8 = cq[15]", "av_port window")
    return t + """
// Two running means over 8 clocks, 9 clocks behind the middle of what they take
module av_port_lp (
    input  wire              clk,
    input  wire signed [7:0] x,
    output wire signed [7:0] y
);
    reg [63:0] xd = 64'd0;                              // the last 8 inputs
    reg signed [10:0] s = 11'sd0;
    reg [87:0] sd = 88'd0;                              // the last 8 sums
    reg signed [13:0] q = 14'sd0;
    wire signed [7:0]  xo = xd[63:56];
    wire signed [10:0] so = sd[87:77];
    always @(posedge clk) begin
        xd <= {xd[55:0], x}; s <= s + x - xo;
        sd <= {sd[76:0], s}; q <= q + s - so;
    end
    wire signed [13:0] r = q + 14'sd32;
    assign y = r[13:6];
endmodule
"""


def edit_rgb(t):
    """One pixel of this core's 704 pixel line is two clocks. The block spreads any line over 1440 clocks, 2.045 a pixel: every 22nd pixel is three clocks wide, and GS/OS' desktop (columns of
    one pixel) shows them as 29 bright upright bars (the user's 1702, 2026-12-28). A line of 676 to 720 pixels goes out at exactly two clocks a pixel, centred; the menu (960) as before."""
    t = sub1(t, r"// T259 P7 \(D21,", "// cores/apple2gs: a copy with whole clocks for each pixel of the core's own picture (tools/gen_mono.py, edit_rgb)\n// T259 P7 (D21,", "av_rgb header")
    t = sub1(t, r"    reg  \[11:0\] hc = 12'd0;\n", "    reg  [11:0] nw = 12'd1440, ha = 12'd418;         // this frame's window: clocks, start\n    wire        pix2 = f_w > 10'd675 && f_w <= 10'd720;\n"
             "    always @(posedge clk) begin nw <= pix2 ? {1'b0, f_w, 1'b0} : NW; ha <= pix2 ? HA0 + (12'd720 - {2'b00, f_w}) : HA0; end\n    reg  [11:0] hc = 12'd0;\n", "av_rgb window")
    t = sub1(t, r"hc == HA0 - 12'd1", "hc == ha - 12'd1", "av_rgb start")
    t = sub1(t, r"hcnt <= NW - 12'd1", "hcnt <= nw - 12'd1", "av_rgb length")
    t = sub1(t, r"if \(hsum >= NW\) begin hacc <= hsum - NW;", "if (hsum >= nw) begin hacc <= hsum - nw;", "av_rgb step")
    # f_w is declared further down in the original
    t = sub1(t, r"    reg \[9:0\]  f_w = 10'd0;\n", "", "av_rgb f_w")
    t = sub1(t, r"    reg  \[11:0\] nw = 12'd1440", "    reg  [9:0]  f_w = 10'd0;\n    reg  [11:0] nw = 12'd1440", "av_rgb f_w up")
    return t


def build(ref, boot, out):
    snes = os.path.join(ref, "cores/snes")
    hd, dst = os.path.join(snes, "mono/host"), os.path.join(out, "mono/host")
    if not os.path.isdir(hd):
        die("%s has no cores/snes/mono/host: it must be a checkout of the tag v0.3.7" % ref)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(hd, dst)
    rom = open(os.path.join(boot, "host/bootrom_core_pkg.vhd"), "rb").read()
    blob = hashlib.sha1(b"blob %d\0" % len(rom) + rom).hexdigest()
    if blob != "886c4cff075681ba3df1a55db1cf78de51772815":
        die("host/bootrom_core_pkg.vhd is not the core boot ROM this was made for (blob %s)" % blob)
    open(os.path.join(dst, "bootrom_pkg.vhd"), "wb").write(rom)
    stub = os.path.join(ref, "cores/c64scpu/mono/stubs/overlay_stub.v")

    def ports(p):
        m = re.search(r"module\s+overlay\s*\((.*?)\);", rd(p), re.S)
        return set(re.findall(r"\b(\w+)\s*(?:,|\Z)", re.sub(r"//[^\n]*", "", m.group(1)).replace("\n", " ").replace("reg", " ")))
    if ports(stub) != ports(os.path.join(hd, "overlay.v")):
        die("overlay_stub.v and overlay.v have different ports")
    os.makedirs(os.path.join(out, "mono/stubs"), exist_ok=True)
    shutil.copy(stub, os.path.join(out, "mono/stubs/overlay_stub.v"))
    l2 = edit_l2(rd(os.path.join(snes, "layer2_snes.v")))
    check_l2(l2)
    wr(os.path.join(out, "layer2_%s.v" % ID), l2)
    shutil.copy(os.path.join(snes, "mono/avid_pins.xdc"), os.path.join(out, "mono/avid_pins.xdc"))
    wr(os.path.join(out, "mono/build_mono.tcl"), edit_tcl(rd(os.path.join(snes, "mono/build_mono.tcl"))))
    wr(os.path.join(out, "mono/build.sh"), rd(os.path.join(snes, "mono/build.sh")).replace("Super Nintendo", "Apple IIgs").replace("snes", ID).replace("(T142)", "(cores/apple2gs)"))
    os.chmod(os.path.join(out, "mono/build.sh"), 0o755)
    wr(os.path.join(dst, "av_port.v"), edit_av(rd(os.path.join(ref, "cores/common/av_port.v"))))
    wr(os.path.join(dst, "av_rgb.v"), edit_rgb(rd(os.path.join(dst, "av_rgb.v"))))
    files = sorted(os.path.relpath(os.path.join(r, f), dst) for r, _, fs in os.walk(dst) for f in fs if f != "FROM")
    frm = rd(os.path.join(hd, "FROM"))
    frm = frm[:frm.index("Files:")] if "Files:" in frm else frm
    wr(os.path.join(dst, "FROM"),
       "Copy of cores/snes/mono/host of TRX64U-MultiCore v0.3.7 (its own FROM follows), made by cores/apple2gs/tools/gen_mono.py. bootrom_pkg.vhd is\n"
       "host/bootrom_core_pkg.vhd (blob 886c4cff07, the boot ROM of a core started by the host, MultiCore #392). The Apple IIgs' clocks come from its own PLL inside layer 2\n"
       "(rtl/trx/gs_clk.v), so top.v and pins.xdc are the SNES copy's. The menu overlay is replaced at build time by mono/stubs/overlay_stub.v (TRX_STUB=overlay).\n"
       "av_port.v is cores/common/av_port.v with a low pass on the colour (edit_av in tools/gen_mono.py). av_rgb.v: whole clocks a pixel for the core's own picture (edit_rgb).\n\n--- the SNES copy's FROM ---\n" + frm + "Files:\n" + "\n".join(files) + "\n")
    return files


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ref", required=True)
    ap.add_argument("--boot")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    boot = a.boot or a.ref
    if not a.check:
        files = build(a.ref, boot, CORE)
        print("gen_mono: wrote layer2_%s.v, mono/ (%d host files)" % (ID, len(files)))
        return
    with tempfile.TemporaryDirectory() as tmp:
        files = build(a.ref, boot, tmp)
        bad = [r for r in ["layer2_%s.v" % ID, "mono/build_mono.tcl", "mono/build.sh", "mono/stubs/overlay_stub.v", "mono/avid_pins.xdc", "mono/host/FROM"] + ["mono/host/" + f for f in files]
               if not os.path.isfile(os.path.join(CORE, r)) or not filecmp.cmp(os.path.join(tmp, r), os.path.join(CORE, r), shallow=False)]
        print("gen_mono --check: " + ("identical" if not bad else "differs: " + ", ".join(bad)))
        sys.exit(bool(bad))


if __name__ == "__main__":
    main()
