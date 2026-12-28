// The register block of the Apple IIgs core (rtl/trx/gs_regs.v and gs_top.v have the whole list) and the offsets in its DDR2 window (0x01000000 + these).
#ifndef APPLE2GS_REGS_H
#define APPLE2GS_REGS_H

#define A2GS_CTRL       0x0A0
#define A2GS_CTRL_HOLD  0x01
#define A2GS_CTRL_COLD  0x02
#define A2GS_CTRL_RUN   0x10
#define A2GS_CTRL_WARM  0x20
#define A2GS_CTRL_ROM01 0x40
#define A2GS_CTRL_FLOPPY 0x80                  /* this start goes past the hard disk */
#define A2GS_CFG0       0x0A1
#define A2GS_VID        0x0A3
#define A2GS_PC         0x0B0
#define A2GS_MISSES     0x0B4
#define A2GS_FB_OVER    0x0C2
#define A2GS_FDD_MOUNT  0x100
#define A2GS_FDD_WP     0x101
#define A2GS_FDD_BT     0x102
#define A2GS_FDD_WSEQ   0x104
#define A2GS_FDD_DIRTY  0x106                   // + 1: the byte
#define A2GS_FDD_STAT   0x108
#define A2GS_FS_DQ      0x10
#define A2GS_HDD_RO     0x10C
#define A2GS_CLOCK      0x110
#define A2GS_NV_ADDR    0x120
#define A2GS_NV_DATA    0x121
#define A2GS_NV_SEQ     0x122
#define A2GS_AROM_ADDR  0x124
#define A2GS_AROM_DATA  0x126

#define A2GS_W_ROM03    0x00800000u             // 256 KB, banks FC-FF
#define A2GS_W_ROM01    0x00840000u             // 128 KB, banks FE-FF
#define A2GS_W_FD       0x01000000u             // four floppy slots
#define A2GS_FD_STRIDE  0x00400000u
#define A2GS_FD_TABLE   0x003F0000u
#endif
