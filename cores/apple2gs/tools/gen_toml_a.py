#!/usr/bin/env python3
"""Writes app/gateware.toml (TOML A: the core's registers as the application's tools name them) from the table below. python3 -I tools/gen_toml_a.py [--check]
The table repeats the headers of rtl/trx/gs_regs.v and gs_top.v; the tree's tools/toml_a_list.py checks the result against the RTL."""
import os, sys
P = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "app/gateware.toml")
# block, module, owner, offset, size, comment, [(name, offset, bits, dir)]
T = [
    ("ident", "gs_top", "base", 0x000, 0x0C, 'the ID "A2GS" (byte 0 first), caps (page 6 = the host\'s pixel layer, RGB565), caps2 (BUILD is there), the build word', [("id", 0, 32, "r"), ("caps", 4, 8, "r"), ("caps2", 5, 8, "r"), ("build", 8, 32, "r")]),
    ("features", "gs_regs", "core", 0x00C, 1, "b0: the hard disk size registers count 512 byte sectors", [("feat", 0, 8, "r")]),
    ("ddr_cal", "gs_top", "base", 0x020, 8, "the host's DDR2 calibration", [("ddr_cal0", 0, 32, "r"), ("ddr_cal1", 4, 32, "r")]),
    ("machine", "gs_regs", "core", 0x0A0, 5, "CTRL (hold, cold, pause, run, warm, ROM 01), speed / ZipGS / sound, RAM / monitor / dots / joystick swap, 60 Hz raster, accelerator slow-downs",
     [("ctrl", 0, 8, "rw"), ("cfg0", 1, 8, "rw"), ("cfg1", 2, 8, "rw"), ("vid", 3, 8, "rw"), ("cfg2", 4, 8, "rw")]),
    ("status", "gs_regs", "core", 0x0B0, 8, "a sample of the address bus, the write queue's idle bit, the cache's misses", [("pc", 0, 8, "r"), ("pc_h", 1, 8, "r"), ("pc_b", 2, 8, "r"), ("idle", 3, 8, "r"), ("misses", 4, 32, "r")]),
    ("video", "gs_top", "core", 0x0C0, 12, "the frame buffers", [("fb_latest", 0, 8, "r"), ("frame_seq", 1, 8, "r"), ("fb_overruns", 2, 16, "r"), ("fb_base", 4, 32, "r"), ("fb_stride", 8, 32, "r")]),
    ("mouse", "gs_regs", "core", 0x0E0, 3, "the USB mouse", [("dx", 0, 8, "w"), ("dy", 1, 8, "w"), ("btn", 2, 8, "w")]),
    ("keys", "gs_regs", "core", 0x0E4, 1, "the USB keyboard as raw keys", [("rawkey", 0, 8, "rw")]),
    ("pad", "gs_regs", "core", 0x0F4, 4, "the USB pads", [("pad1", 0, 16, "w"), ("pad2", 2, 16, "w")]),
    ("floppy", "gs_regs", "core", 0x100, 13, "the four floppy drives and the hard disks' read only bits",
     [("mount", 0, 8, "rw"), ("wp", 1, 8, "w"), ("bit1", 2, 8, "rw"), ("bit2", 3, 8, "rw"), ("wseq", 4, 16, "r"), ("dirty_ix", 6, 8, "w"), ("dirty", 7, 8, "r"), ("stat", 8, 8, "r"), ("hdd_ro", 12, 8, "w")]),
    ("clock", "gs_regs", "core", 0x110, 4, "the time, seconds since 1970", [("time", 0, 32, "w")]),
    ("nvram", "gs_regs", "core", 0x120, 7, "the battery RAM; the ADB controller's ROM", [("nv_addr", 0, 8, "w"), ("nv_data", 1, 8, "rw"), ("nv_seq", 2, 8, "r"), ("arom_addr", 4, 16, "w"), ("arom_data", 6, 8, "w")]),
    ("hd", "gs_regs", "core", 0x180, 24, "the hard disks of slot 7", [("mount0", 0, 8, "w"), ("size0", 4, 16, "w"), ("size0_h", 4 + 2, 8, "w"), ("mount1", 8, 8, "w"), ("size1", 12, 16, "w"), ("size1_h", 12 + 2, 8, "w"), ("mount2", 16, 8, "w"), ("size2", 20, 16, "w"), ("size2_h", 20 + 2, 8, "w")]),
    ("mbox", "gs_regs", "core", 0x1A0, 9, "the sector mailbox", [("status", 0, 8, "r"), ("lba", 4, 32, "r"), ("done", 8, 8, "w")]),
]
o = ["# TOML A of the Apple IIgs core: the gateware's registers as capabilities. Made by tools/gen_toml_a.py; the meaning of every bit is in the headers of rtl/trx/gs_regs.v and gs_top.v.",
     "# The addresses are the host's: 0x101A0000 + the offset in the core's window. Page 6 (0x101A6000) goes to the host's pixel layer and is not named here.",
     "[io]", "iobase = 0x10000000", "u2p_io_base = 0x10100000", "", "[identity]", 'id = "A2GS"', 'block = "ident"', ""]
for n, m, own, off, size, c, ps in T:
    o += ["# %03X: %s" % (off, c), "[[block]]", 'name = "%s"' % n, 'module = "%s"' % m, 'owner = "%s"' % own, "address = 0x%08X" % (0x101A0000 + off), "size = 0x%X" % size]
    for p, po, w, d in ps:
        o += ["  [[block.property]]", '  name = "%s"' % p, "  offset = 0x%X" % po, "  width = %d" % w, '  dir = "%s"' % d]
    o.append("")
t = "\n".join(o)
if "--check" in sys.argv:
    sys.exit(0 if open(P).read() == t else "gateware.toml is not what the table makes")
open(P, "w").write(t)
