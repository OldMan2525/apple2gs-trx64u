#!/usr/bin/env python3
"""Writes app/desc.toml, the core's description: identity, picture, settings, menus, file types, keys. python3 -I tools/gen_desc.py [--check]. (Four drives, three hard disks and seven
file types repeat the same rows; the text parts are below as they appear in the file.)"""
import os, sys
P = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "app/desc.toml")
HEAD = '''# The Apple IIgs' description: identity, picture, ROMs, settings, menus, file types, keys. Made by tools/gen_desc.py. The code behind the operations apple2gs.* and the core's hooks is the
# library app/lib (sdk.toml). Registers are named "block.property" (gateware.toml). Order of the settings: new ones go to the end, stored values keep their meaning.
toml_a = "gateware.toml"
machine_info = "ROM version,Memory,Speed"

[core]
id = "A2GS"
name = "Apple IIgs"
title = "Apple IIgs"
short_title = "IIgs"
folder = "apple2gs"
store = "Apple IIgs Settings"
min_contract = 1
reset_ms = 20
service_op = "apple2gs.service"
service_period_ms = 5
core_id = "apple2gs"
caps = ["floppy", "mouse", "pad"]
hooks = "apple2gs"

# 704 x 240 RGB565: the 640 x 200 picture with its border. A dot of the 640 mode is 3 : 8 on the real monitor; 2 : 5 makes "Integer" two by four output pixels a dot at 1080p (the look of the
# emulators) and "Fit" a little wider than the real tube. Four buffers 1 MiB apart.
[video]
w = 704
h = 240
scale = 3
x0 = 608
y0 = 180
fb_base = 0x01900000
fb_stride = 0x00100000
nbuf = 4
reg_latest = "video.fb_latest"
reg_seq = "video.frame_seq"
reg_fb_base = "video.fb_base"
reg_fb_stride = "video.fb_stride"
aspect_x = 2
aspect_y = 5

# CTRL b3 reads back that the machine is really held
[freeze]
reg_status = "machine.ctrl"
mask = 0x08
timeout_ms = 200

# C= + RUN/STOP + RESTORE opens the menu (CTRL alone and C= alone are keys of the Apple)
[hotkeys]
mod = [61, 63]
actions = [64, 40, 43, 17, 34, 41, 255]
pc_keys = true

# ---- ROMs: one of the two machines is enough; with both the setting "ROM version" chooses
[[rom]]
role = "ROM 03"
names = ["apple2gs.rom", "rom03.rom", "rom03.bin", "rom3.rom", "rom.03", "apple2gs3.rom", "iigs_rom03.rom", "appleiigs3.rom", "341-0748+0728.bin"]
sizes = [262144]
set = 1
put_op = "apple2gs.put_rom03"

[[rom]]
role = "ROM 01"
names = ["apple2gs1.rom", "rom01.rom", "rom01.bin", "rom1.rom", "rom.01", "iigs_rom01.rom", "appleiigs1.rom", "342-0077-b", "342-0077-b.bin", "apple2gs.rom"]
sizes = [131072]
set = 2
put_op = "apple2gs.put_rom01"

# the ROM 03 as its two chips (the second as it reads out of the board: the application puts its halves in order)
[[rom]]
role = "ROM 03, chip 1 of 2"
names = ["341-0728", "341-0728.bin"]
sizes = [131072]
into = 1
at = 0

[[rom]]
role = "ROM 03, chip 2 of 2"
names = ["341-0748", "341-0748.bin"]
sizes = [131072]
into = 1
at = 131072

# optional: the keyboard controller's own ROM, which a few programs read
[[rom]]
role = "ADB ROM"
names = ["adb.rom", "adb.bin", "341s0632-2.bin", "341s0345.bin"]
sizes = [4096]
put_op = "apple2gs.put_adb"

# ---- settings
'''
SET = [  # key, label, group, values, default, when, bind (reg, shift, mask, bytes) or op
    ("ROM version", None, None, ["ROM 03", "ROM 01"], 0, "reset", "apple2gs.set_rom", "with only one ROM file there, that one"),
    ("Speed", None, None, ["1.0 MHz (Apple IIe)", "2.8 MHz (normal)", "3.6 MHz", "4.8 MHz", "7.2 MHz", "14.3 MHz"], 1, "live", ("machine.cfg0", 0, 7, [5, 0, 1, 2, 3, 4]), "1.0 for old Apple II games; 3.6 up: the ZipGS accelerator's speeds"),
    ("Memory", None, None, ["8 MB", "4 MB", "1.25 MB", "1 MB", "256 KB"], 0, "reset", ("machine.cfg1", 0, 7, None), "fast RAM, beside the 128 KB of the video side"),
    ("Accelerator registers", None, None, ["Hidden", "Visible"], 1, "reset", ("machine.cfg0", 4, 1, None), "a ZipGS control panel finds its card at C059-C05F"),
    ("Slow down for", None, None, ["Nothing", "Sound and paddles", "Everything timed"], 2, "live", ("machine.cfg2", 0, 0x1F, [0x00, 0x03, 0x17]), "what makes the accelerator fall back to normal speed for a moment"),
    ("Display type", None, None, ["RGB", "Composite", "White", "Green", "Amber"], 0, "live", ("machine.cfg1", 3, 7, None), "the monitor the Apple II pictures are made for"),
    ("Apple II picture", None, None, ["Full width", "Exact dots"], 0, "live", ("machine.cfg1", 6, 1, None), "560 dots on the width of the 640 mode, or every dot one pixel"),
    ("Sound card", None, None, ["Auto", "Stereo", "Mono"], 0, "live", ("machine.cfg0", 6, 3, None), "the DOC's channels: right and left, or together as the built-in speaker has them"),
    ("Joystick ports", None, "input", ["Normal", "Swapped"], 0, "live", ("machine.cfg1", 7, 1, None), "normal: port 2 is the first joystick"),
    ("Paddle games", None, "input", ["One player", "Two players"], 0, "live", ("machine.cfg2", 5, 1, None), "two players: joystick 1 left / right is paddle 0, joystick 2 is paddle 1"),
    ("Pad map", None, "input", ["Default", "Custom"], 0, "live", "pad.set_map", None),
    ("Mouse Sensitivity", "Mouse sensitivity", "input", [str(i) for i in range(1, 17)], 7, "live", "mouse.sens", None),
    ("Mouse Acceleration", "Mouse acceleration", "input", ["Off", "Adaptive"], 0, "live", "mouse.accel", None),
    ("Video system", None, None, ["NTSC 60 Hz", "PAL 50 Hz"], 0, "live", "apple2gs.set_vsys", "the HDMI and A/V output; the machine itself always makes 59.9 pictures a second"),
    ("LED Load Indicator", None, None, ["On", "Off"], 0, "live", "led.load", None),
]


def q(v):
    return "[" + ", ".join('"%s"' % x if isinstance(x, str) else str(x) for x in v) + "]"


def bind(**k):
    r = []
    for a, v in k.items():
        r.append("{ arg = \"%s\", %s }" % (a, "file = true" if v is True else "text = true" if v is None else "int = %d" % v))
    return "[ " + ", ".join(r) + " ]"


o = [HEAD]
for key, label, group, vals, d, when, b, why in SET:
    if why:
        o.append("# " + why)
    o += ["[[core_setting]]", 'key = "%s"' % key] + (['label = "%s"' % label] if label else []) + (['group = "%s"' % group] if group else []) + ["values = " + q(vals)] + (["default = %d" % d] if d else [])
    if key == "Mouse Sensitivity":
        o.append("base = 1")
    if when == "reset":
        o.append('when = "reset"')
    if isinstance(b, str):
        o.append('apply = "%s"' % b)
    else:
        o.append('reg_bind = { reg = "%s", shift = %d, mask = %d%s }' % (b[0], b[1], b[2], ", bytes = " + q(b[3]) if b[3] else ""))
    o.append("")


def task(label, op, b=None, closes=False, group=None, extra=()):
    o.append("[[task]]")
    if group:
        o.append('group = "%s"' % group)
    o.extend(['label = "%s"' % label, 'op = "%s"' % op])
    if b:
        o.append("bind = " + b)
    if closes:
        o.append("closes_menu = true")
    o.extend(list(extra) + [""])


o.append("# ---- tasks")
task("Reset", "machine.cold_reset", closes=True)
task("CTRL + Reset (keeps the memory)", "apple2gs.warm_reset", closes=True)
task("Reload ROMs, reset", "machine.reload_roms", closes=True)
for k, (l, a, s) in enumerate([("Create blank 140 KB disk", "525", "Name of the new .dsk"), ("Create blank 800 KB disk", "35", "Name of the new .po"), ("Create blank 16 MB hard disk", "hd", "Name of the new .hdv")]):
    task(l, "apple2gs.create", bind(path=None, kind=k), extra=['ask = "%s"' % s, 'ask_state = "apple2gs.suggest.%s"' % a, "pick_dir = true"])
task("Machine state", "apple2gs.info")
task("Map buttons, pad 1", "menu.pad_map_1", group="input")
task("Map buttons, pad 2", "menu.pad_map_2", group="input")

DR = [("3.5\\\" drive 1", "s5d1", 2), ("3.5\\\" drive 2", "s5d2", 3), ("5.25\\\" drive 1", "s6d1", 0), ("5.25\\\" drive 2", "s6d2", 1)]
o.append("# ---- drives: the hard disks are slot 7 (SmartPort), the 3.5\" drives slot 5, the 5.25\" drives slot 6")
for u in range(3):
    o += ["[[media]]", 'name = "Hard disk %d"' % (u + 1), 'state = "apple2gs.hd%d.image"' % u, 'eject_op = "sectors.eject"', "eject_bind = " + bind(unit=u), 'exts = ".hdv,.2mg,.po"', 'mount = "Mount as hard disk %d"' % (u + 1), ""]
for n, s, d in DR:
    o += ["[[media]]", 'name = "%s"' % n, 'state = "apple2gs.%s.image"' % s, 'eject_op = "apple2gs.eject"', "eject_bind = " + bind(drive=d),
          'exts = "%s"' % (".po,.2mg,.dsk,.woz,.img,.dc" if d > 1 else ".dsk,.do,.po,.woz,.nib,.2mg"), 'mount = "Mount in %s"' % n, ""]


def ft(ext, acts):
    o.extend(["[[filetype]]", 'ext = "%s"' % ext])
    for l, op, b, close, job in acts:
        o.extend(["  [[filetype.action]]", '  label = "%s"' % l, '  op = "%s"' % op, "  bind = " + b])
        if close:
            o.append("  closes_menu = true")
        if job:
            o.append("  job = true")
    o.append("")


def fl(d, name):
    return ("Mount in %s" % name, "apple2gs.mount", bind(path=True, drive=d, ro=0), False, True)


def rs(d, name):
    return ("Start from %s" % name, "apple2gs.mount_reset", bind(path=True, drive=d), True, True)


def ro(d, name):
    return ("Read only in %s" % name, "apple2gs.mount", bind(path=True, drive=d, ro=1), False, True)


N = {d: n for n, s, d in DR}
HD = [("Start from hard disk 1", "apple2gs.hd_boot", bind(path=True, unit=0), True, False)] + [("Mount as hard disk %d" % (u + 1), "apple2gs.hd_mount", bind(path=True, unit=u), False, False) for u in range(3)]
S35, S525 = [rs(2, N[2]), fl(2, N[2]), fl(3, N[3])], [rs(0, N[0]), fl(0, N[0]), fl(1, N[1])]
o.append("# ---- files: a disk goes only into a drive that fits it (the application looks into the file); .po and .2mg can be any of the three")
ft(".hdv", HD)
ft(".po", S35 + HD + S525)
ft(".2mg", S35 + HD + S525)
ft(".woz", S35 + [ro(2, N[2])] + S525 + [ro(0, N[0])])
ft(".dsk", S525 + [ro(0, N[0])] + S35)
ft(".do", S525 + [ro(0, N[0])])
ft(".nib", S525)
ft(".img", S35 + HD)
ft(".dc", S35)
o.append('''# ---- the slots "Persist medium mounts" and the media sets keep, by the names of app/lib/apple2gs.cc slot_names
[mount]
names = ["S6D1", "S6D2", "S5D1", "S5D2"]

# the hard disks, served sector by sector through the mailbox (rtl/trx/gs_hdd.v); the staging sector is at 0x880000 in the DDR2 window
[sector_media]
prefix = "HD"
nunits = 3
mount_reg = 0x180
mount_step = 8
feat_reg = 0x00C
feat_sectors = 0x01
mbox_status = 0x1A0
mbox_lba = 0x1A4
mbox_done = 0x1A8
stage_off = 0x880000
idle_sync_ms = 1000
done_tag_mask = 0xF0

# the USB mouse as the Apple's own
[mouse]
kind = "counters"
reg_dx = "mouse.dx"
reg_dy = "mouse.dy"
reg_btn = "mouse.btn"
clamp = 4000
step = 100
interval_ms = 8

# the USB pads: the joystick, its four buttons and three keys
[pad]
output = "registers"
regs = ["pad.pad1", "pad.pad2"]
buttons = ["Up", "Down", "Left", "Right", "Button 0", "Button 1", "Button 2", "Button 3", "Return", "Space", "Esc"]
default = ["up", "down", "left", "right", "face_bottom", "face_right", "face_left", "face_top", "start", "l", "select"]
''')
o.append("# the USB keyboard as raw keys: the gateware takes HID usages (rtl/trx/gs_kbd.v). Alt = Open Apple (Command), Windows / Cmd = Option, CTRL + F11 = Reset")
hid = [i if 4 <= i <= 0x64 else 255 for i in range(0x65)]
o += ["[rawkeys]", 'reg = "keys.rawkey"', "hid = " + str(hid), "mod = [104, 105, 106, 107, 108, 109, 110, 111]", "caps_usage = 255", "caps_code = 255", ""]
for n, r, b in [("CTRL (b3 held, b4 run, b6 ROM 01)", "machine.ctrl", 1), ("CFG0", "machine.cfg0", 1), ("CFG1", "machine.cfg1", 1), ("CFG2", "machine.cfg2", 1), ("VID", "machine.vid", 1), ("FB_LATEST", "video.fb_latest", 1),
                ("FRAME_SEQ", "video.frame_seq", 1), ("FB_OVERRUNS", "video.fb_overruns", 2), ("cache misses", "status.misses", 4), ("drives mounted", "floppy.mount", 1), ("floppy status", "floppy.stat", 1),
                ("mailbox", "mbox.status", 1), ("mailbox LBA", "mbox.lba", 4)]:
    o += ["[[report_reg]]", 'name = "%s"' % n, 'reg = "%s"' % r, "bytes = %d" % b]
t = "\n".join(o) + "\n"
if "--check" in sys.argv:
    sys.exit(0 if open(P).read() == t else "desc.toml is not what gen_desc.py makes")
open(P, "w").write(t)
