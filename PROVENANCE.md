# Provenance

Where every third-party or derived part comes from, under which terms, and what was changed. State: 2026-12-28 (release v0.3.8).
Rights holders who see a problem with any part listed here: please open an issue, and the part concerned is removed.

## 1. The machine: MiSTer-devel/Apple-IIgs_MiSTer
https://github.com/MiSTer-devel/Apple-IIgs_MiSTer, commit `7adecdeaabd8bf00598bd8007f01fa2cc3bfbc63`. The project is GPL-3.0-or-later (its README and `LICENSE`). No licence header is edited.

- `cores/apple2gs/rtl/src/`: files as they are upstream, byte for byte; their sha256 are in [`cores/apple2gs/rtl/NOTICE`](cores/apple2gs/rtl/NOTICE).
- `cores/apple2gs/rtl/iigs/`: changed copies. `cores/apple2gs/rtl/diff-from-upstream.patch` holds the changes and `NOTICE` says in short what each one is for.

| Files | Terms as written in the file |
|---|---|
| src/65C816/*.sv, *.v; iigs/P65C816.sv, AddrGen.sv, mcode.sv | srg320 (original VHDL), Alan Steremberg (Verilog conversion and IIgs changes): GPL v3 or later |
| src/mmu.sv, vgc.v; iigs/iigs.sv, adb.v | Pierre Cornier, Steven A. Wilson, Alan Steremberg: GPL v3 or later |
| src/es5503.v | Steven A. Wilson: GPL v3 or later |
| iigs/hdd.v | Steven A. Wilson, the AppleWin project (original controller interface): GPL v3 or later |
| iigs/iwm_woz.v, iwm_flux.v, flux_drive.v | Alan Steremberg: GPL v3 or later |
| src/scc8530.v | the minimigmac project (original Mac Plus SCC), Alan Steremberg (IIgs rework): GPL v3 or later |
| src/uart/rxuart.v, txuart.v | Gisselquist Technology, LLC (ZipCPU, wbuart32): GPL v3 or later |
| src/dhr_lut.vh, paddle_timer.v, scc_iigs_wrapper.v, soundglu.v, video_timing.v, zipgs_regs.sv, 65C816/README.md; iigs/clock_divider.v, prtc.v, sound.v | no licence text in the file: the project's GPL-3.0-or-later |

Data and firmware, `cores/apple2gs/rtl/rom/`:

| File | Origin | Terms |
|---|---|---|
| hdd.a65, hdd.hex | the slot 7 hard disk's boot firmware, upstream's; its header names the AppleWin authors (Michael O'Brien, Oliver Schmidt, Tom Charlesworth, Michael Pohoreski) and Robert Hoem. Changed here: a disk without a boot block is passed over. hdd.hex is hdd.a65 put through the assembler acme | GPL v2 or later |
| pram_init.hex | upstream's default contents of the battery RAM | as the project |
| chr_kegs.mem | the character set, made by `cores/apple2gs/tools/gen_chr.py` (upstream's script, unchanged) from the font of Kent Dickey's KEGS. Not Apple's character ROM | GPL-3.0 |

Not taken: the MiSTer framework, the SDRAM controller, the WOZ file controllers, and the cards (modem, serial, MIDI, Ethernet, TransWarp GS, Phasor / Mockingboard).

## 2. Copied or derived from TRX64U-MultiCore
https://github.com/Jondalar/TRX64U-MultiCore by Alex Damhuis, GPL-3.0-or-later.

| Files under `cores/apple2gs/` | Source | Change |
|---|---|---|
| mono/host/** | cores/snes/mono/host at tag v0.3.7 (`d33b827f`) | made by `tools/gen_mono.py` (`--check` compares), which holds every edit: `bootrom_pkg.vhd` is the host's `bootrom_core_pkg.vhd`; `av_port.v` (from cores/common) has a filter on the colour; `av_rgb.v` gives every pixel of this core the same width. History: `mono/host/FROM` |
| mono/build_mono.tcl, layer2_apple2gs.v | cores/snes/mono/build_mono.tcl, cores/snes/layer2_snes.v at the same tag | made by `tools/gen_mono.py` |
| mono/avid_pins.xdc | cores/snes/mono/avid_pins.xdc at the same tag | copy |
| mono/stubs/overlay_stub.v | cores/c64scpu (the same file as in cores/neogeo) | copy |

Third-party parts inside `mono/host` keep their notices: `hdmi_enc/` is the HDMI encoder of Sameer Puri (https://github.com/hdl-util/hdmi; `LICENSE-MIT`, `LICENSE-APACHE` beside it);
`rv_icache.vhd` names Gideon's Logic B.V. (2023). The rest of the host is built from your own MultiCore checkout and is not in this repository. The app is linked with the published SDK
0.8.1 (https://github.com/trx64-mc/sdk-foundation), which is not in this repository either.

## 3. From the same author's other cores
`rtl/trx/gs_pixw.v`, `gs_regs.v` and `gs_top.v` follow the Commander X16 core (https://github.com/OldMan2525/x16-trx64u, `cores/x16/rtl/trx`), whose frame writer, register block and top follow
MultiCore's SNES core. GPL-3.0-or-later.

## 4. Written for this project
Everything else under `cores/apple2gs/` (`rtl/trx`, `app`, `sim`, `tools`, `logo`) and `scripts/`: OldMan2525, GPL-3.0-or-later. The simulator's test ROM is made from `sim/sys/testrom.s`, which is ours.

The 5.25" and 3.5" disk formats in `app/lib/gs_gcr.cc` are written from their published descriptions; the result was compared with the codec of greaseweazle (https://github.com/keirf/greaseweazle), no
code of which is here.

No Apple ROM, ADB controller firmware or disk image is in this repository or in a release.
