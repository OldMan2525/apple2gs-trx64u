#!/usr/bin/env python3
"""logo/logo-32.png and logo/icon.rgb565 (32 x 32, little endian): the letters II GS, drawn here. python3 tools/gen_logo.py (needs Pillow)"""
import os, struct
from PIL import Image
D = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "logo")
G = {"I": ["111", "010", "010", "010", "010", "010", "111"], "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"], "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"]}
im = Image.new("RGB", (32, 32), (30, 32, 44))
def put(ch, x, y, s, c):
    for j, r in enumerate(G[ch]):
        for i, b in enumerate(r):
            if b == "1":
                for a in range(s):
                    for e in range(s):
                        im.putpixel((x + i * s + a, y + j * s + e), c)
put("I", 8, 3, 1, (235, 235, 240)); put("I", 13, 3, 1, (235, 235, 240))
put("G", 4, 13, 2, (120, 200, 255)); put("S", 18, 13, 2, (255, 170, 90))
for x in range(4, 28):
    im.putpixel((x, 29), (120, 220, 130))
os.makedirs(D, exist_ok=True); im.save(D + "/logo-32.png")
open(D + "/icon.rgb565", "wb").write(b"".join(struct.pack("<H", (r >> 3) << 11 | (g >> 2) << 5 | b >> 3) for r, g, b in im.getdata()))
