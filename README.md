# Apple IIgs for TRX64U MultiCore (C64 Ultimate)

An Apple IIgs as a large core for TRX64U MultiCore, host 0.4.0 and SDK 0.10.0 (the machine of v0.3.8 with a new menu app).
Each release has two files: `apple2gs.cor` for the XC7A50T (C64 Ultimate; runs there, 2026-12-30) and `apple2gs_100T.cor` for the XC7A100T, which runs on real hardware too (2026-12-31). The host refuses the file of the other FPGA. The machine is [Apple-IIgs_MiSTer](https://github.com/MiSTer-devel/Apple-IIgs_MiSTer); memory,
picture, disks, keyboard and the application are this port's.

**State: early and experimental.** GS/OS and Apple II disks start on a C64 Ultimate; other parts have only run in simulation: see [What was checked](#what-was-checked).
Reports are welcome as GitHub issues: the ROM version, the file's name, what you did and what you saw.

## What is in it
- 65C816 at 2.8 MHz, 1 MHz for old Apple II games, or accelerated to 3.6, 4.8, 7.2 or 14.3 MHz (ZipGS, with its registers for the control panel software)
- up to 8 MB of fast RAM beside the 128 KB of the video side; ROM 03 or ROM 01
- all Apple II modes and Super Hi-Res with its border; RGB, composite, white, green or amber display
- Ensoniq 5503 sound, 32 oscillators, stereo
- two 3.5" and two 5.25" drives, read and write: `.woz` (bit for bit), `.dsk`, `.do`, `.po`, `.nib`, `.2mg`, DiskCopy 4.2 (read only)
- three SmartPort hard disks in slot 7: `.hdv`, `.po`, `.2mg`
- clock, battery RAM kept in a file, ADB keyboard and mouse
- the C64's keyboard by the symbols on its keys, a USB keyboard, a USB mouse, the C64's joystick ports and two USB pads

Not in it: serial ports to the outside, printer, modem, Ethernet, Mockingboard, TransWarp GS.

## You need
An Apple IIgs ROM in the core's `roms` folder: ROM 03 (262,144 bytes: `apple2gs.rom`, `rom03.rom`, or the two chips `341-0728` and `341-0748`) or ROM 01 (131,072 bytes: `rom01.rom`,
`342-0077-b`). Optional: the ADB controller's ROM (4,096 bytes, `adb.rom`). None of them is part of this repository, and there are no disk images either.

## Keys of the C64 keyboard
| C64 | Apple | C64 | Apple |
|---|---|---|---|
| C= | Open Apple (Command) | F1 | Option (Solid Apple) |
| CTRL | Control | RUN/STOP | Esc |
| left arrow | Tab | F3 | Caps Lock |
| F5 | Clear | F7 | Reset (with CTRL) |
| up arrow | `^` (SHIFT: `~`) | pound | `\` (SHIFT: `\|`) |
| SHIFT `:` `;` | `[` `]` | SHIFT `+` `*` | `{` `}` |
| SHIFT `@` | backtick | SHIFT `-` | `_` |

C= + CTRL + F7 starts the machine anew, CTRL + F7 is a plain reset. The menu opens with C= + RUN/STOP + RESTORE or the menu button.

A USB keyboard: Alt is Open Apple (Command), Windows / Cmd is Option, CTRL + F11 is Reset.

## Hints
- **Keep a copy of every disk image you use.** What the machine writes goes back into the file. *Read only in ...* in the file browser protects a floppy image.
- Many Apple II games were made for 1 MHz: when a game runs too fast or its joystick drifts, set *Speed* to *1.0 MHz* and calibrate the joystick again.
- *Start from hard disk 1* in the file browser is the quickest way to GS/OS; a ready made hard disk image of it is the easiest start.
- Blank disks: a new 3.5" disk asks to be initialised as soon as it is in the drive; for a 5.25" or a hard disk, put it in first and then start GS/OS.
- *Video system* chooses 50 or 60 Hz for HDMI and the A/V port.
- A 1702 or another S-Video monitor: the colour on the A/V port is filtered, because fine colour patterns (the GS/OS desktop) otherwise show slanted moving bars. On a composite cable some of them stay.

## What was checked
On a C64 Ultimate, with a ROM 03: GS/OS 6.0.2 from a hard disk image to the Finder with 8 MB, the USB mouse, HDMI, a Commodore 1702 on the A/V port, BASIC, DOS 3.3 and a game (Stellar 7) from
5.25" `.dsk` images, saving in DOS 3.3, an Xbox pad on USB as the joystick (at 1 MHz), the System 6.0.4 install disk from a 3.5" image, the green and amber display. In GS/OS: initialising and writing blank 3.5", 5.25" and 16 MB
hard disks made in the menu, and starting from such a hard disk after copying a system to it. The accelerated speeds up to 14.3 MHz.

Not tried on a C64 Ultimate yet, so the places to look for bugs: `.woz` and `.nib`, Ensoniq sound, Atari joysticks in the C64 ports, ROM 01, the battery RAM's file, an
ADB controller ROM.

In simulation: the whole machine with a test program of its own (memory, video, sound, reading and writing disks, hard disk, joystick, keyboard) at 2.8 and 14.3 MHz; the start of a ROM 03; Vivado's netlist against the source; the
track format against an independent codec.

## Building
`cores/apple2gs` goes into a checkout of TRX64U-MultiCore v0.4.0. `cores/apple2gs/mono/build.sh` makes the bitstream (Vivado 2024.1), `tools/sdk_core_app.sh` of that tree links the menu from the SDK
package 0.10.0, `tools/pack_large_cor.sh` puts both into the `.cor`; `scripts/v0400.sh` does all of it, for both FPGAs. The benches are in `cores/apple2gs/sim` (verilator) and `cores/apple2gs/app/tests` (g++).

## Licence and credits
GPL-3.0-or-later (`LICENSE`). Where every part comes from: [PROVENANCE.md](PROVENANCE.md) and [CREDITS.md](CREDITS.md); changes and checksums of the upstream files: `cores/apple2gs/rtl/NOTICE`. The Apple IIgs core is by Pierre Cornier, Steven A. Wilson and Alan Steremberg, with the
65C816 by srg320 and a character set from Kent Dickey's KEGS. MultiCore and its SDK are by Alex Damhuis (Jondalar). The host files in `cores/apple2gs/mono/host` are copies of his.
