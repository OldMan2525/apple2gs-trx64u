// The track codecs both ways: every sector of every track comes back, the track lengths are what the gateware's disk speed expects, damage is noticed.
#include "gs_gcr.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int bad, n;
static void ck(bool ok, const char *what, int a, int b) { n++; if (!ok && bad++ < 20) printf("FAIL %s (%d, %d)\n", what, a, b); }
// Not our decoder: the way the disk ROM ($C65C) and DOS 3.3's RWTS put a sector together. The first nibble goes to $300+$55, the 86th to $300; byte Y takes its low bits from
// $300+X with X from $55 down, two bits shifted out at a time. The codec's own round trip cannot see an order that is wrong on both sides (board, 2026-12-27: every byte's low two bits wrong).
static bool boot_rom_reads(const uint8_t *t, uint32_t bits, const uint8_t *s)
{
    static uint8_t by[8192]; int m = 0; uint32_t v = 0;
    for (uint32_t i = 0; i < bits && m < 8192; i++) { v = v << 1 | (uint32_t)(t[i >> 3] >> (7 - (i & 7)) & 1); if (v & 0x80) { by[m++] = (uint8_t)v; v = 0; } }
    int un[256]; int k = 0;
    for (int c = 0x96; c < 256; c++) {                    // the valid bytes: bit 7, no two zeros in a row beyond one pair, two ones side by side in bits 0 to 6
        const int z = ~c & 0xFF; int pairs = 0; for (int q = 0; q < 7; q++) pairs += (z >> q & 3) == 3;
        un[c] = pairs <= 1 && (c & (c >> 1) & 0x3F) && c != 0xAA && c != 0xD5 ? k++ : -1;
    }
    if (k != 64) return false;
    int sec = 0;
    for (int i = 0; i + 346 < m; i++) if (by[i] == 0xD5 && by[i + 1] == 0xAA && by[i + 2] == 0xAD) {
        uint8_t low[86], d[256], a = 0; const uint8_t *q = by + i + 3;
        for (int y = 0x55; y >= 0; y--) low[y] = a ^= (uint8_t)un[*q++];
        for (int y = 0; y < 256; y++) d[y] = a ^= (uint8_t)un[*q++];
        if (a != un[*q]) return false;
        for (int y = 0, x = 0x55; y < 256; y++, x = x ? x - 1 : 0x55) for (int c = 0; c < 2; c++) { d[y] = (uint8_t)(d[y] << 1 | (low[x] & 1)); low[x] >>= 1; }
        if (sec > 15 || memcmp(d, s + 256 * sec++, 256)) return false;
    }
    return sec == 16;
}
int main()
{
    static uint8_t t[GS_TRACK_BYTES], s[12 * 512], d[12 * 512];
    srand(1);
    for (int trk = 0; trk < 40; trk++) {
        for (int i = 0; i < 4096; i++) s[i] = (uint8_t)rand();
        const uint32_t b = gs_enc_525(t, s, 254, trk);
        ck(b > 50900 && b <= 51200, "5.25 length", trk, (int)b);
        memset(d, 0, sizeof(d));
        ck(gs_dec_525(t, b, d, trk) == 0xFFFF && !memcmp(s, d, 4096), "5.25 round trip", trk, (int)gs_dec_525(t, b, d, trk));
        ck(boot_rom_reads(t, b, s), "5.25 as the boot ROM reads it", trk, 0);
        // rotated by a few bits, as after a write that began elsewhere
        static uint8_t r[GS_TRACK_BYTES];
        const uint32_t off = (uint32_t)rand() % b;
        for (uint32_t k = 0; k < b; k++) { uint32_t q = (k + off) % b; uint8_t m = (uint8_t)(0x80 >> (k & 7)); r[k >> 3] = (uint8_t)((r[k >> 3] & ~m) | ((t[q >> 3] >> (7 - (q & 7)) & 1) ? m : 0)); }
        ck(gs_dec_525(r, b, d, trk) == 0xFFFF, "5.25 rotated", trk, (int)off);
        t[b / 16] ^= 0x10;
        ck(gs_dec_525(t, b, d, trk) != 0xFFFF || !memcmp(s, d, 4096), "5.25 damage", trk, 0);
    }
    for (int c = 0; c < 80; c++) for (int sd = 0; sd < 2; sd++) {
        const int ns = GS_SECT_35(c);
        for (int i = 0; i < ns * 512; i++) s[i] = (uint8_t)rand();
        const uint32_t b = gs_enc_35(t, s, c, sd, 2);
        ck(b <= GS_TRACK_BYTES * 8 && b > 50000 && b < 76200, "3.5 length", c, (int)b);
        ck(gs_dec_35(t, b, d, c, sd) == (1u << ns) - 1 && !memcmp(s, d, (size_t)ns * 512), "3.5 round trip", c, sd);
        t[b / 16] ^= 0x04;
        const uint32_t g = gs_dec_35(t, b, d, c, sd);
        ck(g != (1u << ns) - 1 || !memcmp(s, d, (size_t)ns * 512), "3.5 damage", c, (int)g);
    }
    ck(gs_block_35(79, 1, 2) + 8 == 1600, "800 KB", 0, 0);
    ck(gs_block_35(79, 0, 1) + 8 == 800, "400 KB", 0, 0);
    int seen = 0, seen2 = 0; for (int p = 0; p < 16; p++) { seen |= 1 << gs_skew_dos(p); seen2 |= 1 << gs_skew_prodos(p); }
    ck(seen == 0xFFFF && seen2 == 0xFFFF && gs_skew_prodos(2) == 1 && gs_skew_dos(1) == 7, "skew", 0, 0);
    // .nib: the bytes of an encoded track as a Disk II reads them, back into a track
    for (int i = 0; i < 4096; i++) s[i] = (uint8_t)rand();
    uint32_t b = gs_enc_525(t, s, 254, 17); static uint8_t nib[6656]; uint32_t pos = 0;
    for (int i = 0; i < 6656; i++) { uint32_t v = 0; do { v = v << 1 | (uint32_t)(t[pos >> 3] >> (7 - (pos & 7)) & 1); pos = (pos + 1) % b; } while (!(v & 0x80)); nib[i] = (uint8_t)v; }
    b = gs_enc_nib(t, nib, 6656);
    ck(b < 57000 && gs_dec_525(t, b, d, 17) == 0xFFFF && !memcmp(s, d, 4096), "nib", (int)b, (int)gs_dec_525(t, b, d, 17));
    printf("%s test_gs_gcr: %d checks, %d failed\n", bad ? "FAIL" : "PASS", n, bad);
    return bad != 0;
}
