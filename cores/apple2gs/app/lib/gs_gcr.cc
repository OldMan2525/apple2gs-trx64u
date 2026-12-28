// See gs_gcr.h. 5.25": Apple DOS 3.3 / ProDOS 6-and-2 (Beneath Apple DOS, chapter 3). 3.5": Sony 6-and-2 with its three running checksums and 12 tag bytes.
#include "gs_gcr.h"
#include <string.h>

static const uint8_t g62[64] = {
    0x96, 0x97, 0x9A, 0x9B, 0x9D, 0x9E, 0x9F, 0xA6, 0xA7, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF, 0xCB, 0xCD, 0xCE, 0xCF, 0xD3,
    0xD6, 0xD7, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF, 0xE5, 0xE6, 0xE7, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE, 0xEF, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0xFF };

static const uint8_t *ungcr()
{
    static uint8_t t[256];
    if (!t[0]) {
        memset(t, 0x80, sizeof(t));
        for (int i = 0; i < 64; i++) {
            t[g62[i]] = (uint8_t)i;
        }
    }
    return t;
}

// The writer works on whole bytes: a 3.5" disk is 1.5 million nibbles and the application's processor runs at 100 MHz
struct BitW {
    uint8_t *p;
    uint32_t n;
    uint32_t acc;
    explicit BitW(uint8_t *track) : p(track), n(0), acc(0) { }
    inline void put(uint32_t v, uint32_t bits)
    {
        const uint32_t k = n & 7;
        acc = (acc << bits) | v;
        n += bits;
        uint32_t have = k + bits;
        uint8_t *q = p + ((n - have) >> 3);
        while (have >= 8) {
            have -= 8;
            *q++ = (uint8_t)(acc >> have);
        }
        acc &= 0x7F;
    }
    inline void b(uint32_t v) { put(v, 8); }
    void sync(int k) { while (k-- > 0) { put(0x3FC, 10); } }
    void e44(int v) { b((uint32_t)(v >> 1 | 0xAA)); b((uint32_t)(v | 0xAA)); }
    uint32_t end()                                         // the last bits, the rest of the byte 0
    {
        if (n & 7) {
            p[n >> 3] = (uint8_t)(acc << (8 - (n & 7)));
        }
        return n;
    }
};

// The read side of the controller: a byte is there when a 1 has reached bit 7
struct BitR {
    const uint8_t *p;
    uint32_t bits, pos, used;
    int byte()
    {
        uint32_t v = 0;
        do {
            v = v << 1 | (uint32_t)(p[pos >> 3] >> (7 - (pos & 7)) & 1);
            pos = pos + 1 >= bits ? 0 : pos + 1;
            used++;
        } while (!(v & 0x80) && used < 3 * bits);
        return (int)(v & 0xFF);
    }
    // looks for D5 AA x; false when the disk has gone round
    bool mark(int third, uint32_t limit)
    {
        int a = 0, b = 0;
        while (used < limit) {
            const int c = byte();
            if (a == 0xD5 && b == 0xAA && c == third) {
                return true;
            }
            a = b;
            b = c;
        }
        return false;
    }
};

int gs_skew_dos(int p)
{
    static const uint8_t t[16] = { 0, 7, 14, 6, 13, 5, 12, 4, 11, 3, 10, 2, 9, 1, 8, 15 };
    return t[p & 15];
}

int gs_skew_prodos(int p) { return (p & 1) ? 8 + (p & 15) / 2 : (p & 15) / 2; }

uint32_t gs_enc_525(uint8_t *track, const uint8_t *sec, int vol, int trk)
{
    BitW w(track);
    for (int s = 0; s < 16; s++) {
        w.sync(22);
        w.b(0xD5); w.b(0xAA); w.b(0x96);
        w.e44(vol); w.e44(trk); w.e44(s); w.e44(vol ^ trk ^ s);
        w.b(0xDE); w.b(0xAA); w.b(0xEB);
        w.sync(6);
        w.b(0xD5); w.b(0xAA); w.b(0xAD);
        const uint8_t *d = sec + s * 256;
        uint8_t n[342];
        memset(n, 0, 86);
        for (int i = 0; i < 256; i++) {
            const int two = (d[i] & 1) << 1 | (d[i] >> 1 & 1);
            n[i % 86] = (uint8_t)(n[i % 86] | two << (2 * (i / 86)));
            n[86 + i] = (uint8_t)(d[i] >> 2);
        }
        uint8_t last = 0;
        for (int i = 0; i < 342; i++) {                     // the first nibble carries the low bits of bytes 0, 86 and 172 (DOS keeps its buffer the other way round and sends it from the end)
            const uint8_t v = n[i];
            w.b(g62[v ^ last]);
            last = v;
        }
        w.b(g62[last]);
        w.b(0xDE); w.b(0xAA); w.b(0xEB);
    }
    while (w.n + 10 <= GS_BITS_525) {
        w.sync(1);
    }
    return w.end();
}

uint32_t gs_dec_525(const uint8_t *track, uint32_t bits, uint8_t *sec, int trk)
{
    const uint8_t *u = ungcr();
    uint32_t got = 0;
    if (bits < 1000) {
        return 0;
    }
    BitR r = { track, bits, 0, 0 };
    while (r.used < bits && r.mark(0x96, bits + 4000)) {
        int f[4];
        for (int i = 0; i < 4; i++) {
            const int a = r.byte(), b = r.byte();
            f[i] = (a << 1 | 1) & b;
        }
        if ((f[0] ^ f[1] ^ f[2] ^ f[3]) || f[1] != trk || f[2] > 15 || (got >> f[2] & 1)) {
            continue;
        }
        const uint32_t at = r.used;
        if (!r.mark(0xAD, at + 600)) {
            r.used = at;
            continue;
        }
        uint8_t n[342], last = 0;
        bool ok = true;
        for (int i = 0; i < 343 && ok; i++) {
            const uint8_t v = u[r.byte()];
            ok = !(v & 0x80);
            last ^= v;
            if (i < 342) {
                n[i] = last;
            }
        }
        if (!ok || last) {
            continue;
        }
        uint8_t *d = sec + f[2] * 256;
        for (int i = 0; i < 256; i++) {
            const int two = n[i % 86] >> (2 * (i / 86)) & 3;
            d[i] = (uint8_t)(n[86 + i] << 2 | (two & 1) << 1 | two >> 1);
        }
        got |= 1u << f[2];
    }
    return got;
}

// ---- 3.5" ---------------------------------------------------------------------------------------------------------------------------------
uint32_t gs_block_35(int cyl, int side, int sides)
{
    uint32_t b = 0;
    for (int c = 0; c < cyl; c++) {
        b += (uint32_t)(GS_SECT_35(c) * sides);
    }
    return b + (uint32_t)(side ? GS_SECT_35(cyl) : 0);
}

uint32_t gs_enc_35(uint8_t *track, const uint8_t *blk, int cyl, int side, int sides)
{
    static const uint32_t len[5] = { 76140, 69930, 63550, 57140, 50840 };       // two microsecond cells in a turn at the zone's speed
    const int ns = GS_SECT_35(cyl);
    const uint32_t total = len[cyl / 16];
    BitW w(track);
    for (int k = 0; k < ns; k++) {
        const int s = (k & 1) ? (ns + 1) / 2 + k / 2 : k / 2;                    // two to one
        const uint32_t end = total * (uint32_t)(k + 1) / (uint32_t)ns;           // the gaps share what is left
        w.sync(10);
        const int sd = side << 5 | cyl >> 6, fmt = sides == 2 ? 0x22 : 0x02;
        w.b(0xD5); w.b(0xAA); w.b(0x96);
        w.b(g62[cyl & 63]); w.b(g62[s]); w.b(g62[sd]); w.b(g62[fmt]); w.b(g62[(cyl ^ s ^ sd ^ fmt) & 63]);
        w.b(0xDE); w.b(0xAA);
        w.sync(5);
        w.b(0xD5); w.b(0xAA); w.b(0xAD); w.b(g62[s]);
        uint8_t buf[525];
        memset(buf, 0, 12);
        memcpy(buf + 12, blk + s * 512, 512);
        buf[524] = 0;
        uint32_t c1 = 0, c2 = 0, c3 = 0;
        for (int i = 0, j = 0; i < 175; i++) {
            c1 = (c1 & 0xFF) << 1;
            if (c1 & 0x100) { c1++; }
            uint8_t v = buf[j++];
            c3 += v;
            if (c1 & 0x100) { c3++; c1 &= 0xFF; }
            const uint32_t b1 = (v ^ c1) & 0xFF;
            v = buf[j++];
            c2 += v;
            if (c3 > 0xFF) { c2++; c3 &= 0xFF; }
            const uint32_t b2 = (v ^ c3) & 0xFF;
            uint32_t b3 = 0;
            if (i < 174) {
                v = buf[j++];
                c1 += v;
                if (c2 > 0xFF) { c1++; c2 &= 0xFF; }
                b3 = (v ^ c2) & 0xFF;
            }
            w.b(g62[(b1 & 0xC0) >> 2 | (b2 & 0xC0) >> 4 | (b3 & 0xC0) >> 6]);
            w.b(g62[b1 & 63]);
            w.b(g62[b2 & 63]);
            if (i < 174) { w.b(g62[b3 & 63]); }
        }
        w.b(g62[(c1 & 0xC0) >> 6 | (c2 & 0xC0) >> 4 | (c3 & 0xC0) >> 2]);
        w.b(g62[c3 & 63]); w.b(g62[c2 & 63]); w.b(g62[c1 & 63]);
        w.b(0xDE); w.b(0xAA); w.b(0xFF);
        while (w.n + 10 <= end) {
            w.sync(1);
        }
    }
    return w.end();
}

uint32_t gs_dec_35(const uint8_t *track, uint32_t bits, uint8_t *blk, int cyl, int side)
{
    const uint8_t *u = ungcr();
    const int ns = GS_SECT_35(cyl);
    uint32_t got = 0;
    if (bits < 1000) {
        return 0;
    }
    BitR r = { track, bits, 0, 0 };
    while (r.used < bits && r.mark(0x96, bits + 7000)) {
        const int t = u[r.byte()], s = u[r.byte()], sd = u[r.byte()], fmt = u[r.byte()], ck = u[r.byte()];
        if ((t | s | sd | fmt | ck) & 0x80 || (t ^ s ^ sd ^ fmt) != ck || t != (cyl & 63) || s >= ns || sd >> 5 != side || (sd & 1) != cyl >> 6 || (got >> s & 1)) {
            continue;
        }
        const uint32_t at = r.used;
        if (!r.mark(0xAD, at + 800)) {
            r.used = at;
            continue;
        }
        if (u[r.byte()] != s) {
            continue;
        }
        uint8_t buf[525];
        uint32_t c1 = 0, c2 = 0, c3 = 0;
        bool ok = true;
        for (int i = 0, j = 0; i < 175 && ok; i++) {
            const uint32_t h = u[r.byte()], x1 = u[r.byte()], x2 = u[r.byte()], x3 = i < 174 ? u[r.byte()] : 0;
            ok = !((h | x1 | x2 | x3) & 0x80);
            const uint32_t b1 = x1 | (h << 2 & 0xC0), b2 = x2 | (h << 4 & 0xC0), b3 = x3 | (h << 6 & 0xC0);
            c1 = (c1 & 0xFF) << 1;
            if (c1 & 0x100) { c1++; }
            uint8_t v = (uint8_t)(b1 ^ c1);
            c3 += v;
            if (c1 & 0x100) { c3++; c1 &= 0xFF; }
            buf[j++] = v;
            v = (uint8_t)(b2 ^ c3);
            c2 += v;
            if (c3 > 0xFF) { c2++; c3 &= 0xFF; }
            buf[j++] = v;
            if (i < 174) {
                v = (uint8_t)(b3 ^ c2);
                c1 += v;
                if (c2 > 0xFF) { c1++; c2 &= 0xFF; }
                buf[j++] = v;
            }
        }
        if (!ok) {
            continue;
        }
        const uint32_t h = u[r.byte()], y3 = u[r.byte()], y2 = u[r.byte()], y1 = u[r.byte()];
        if ((h | y1 | y2 | y3) & 0x80 || (y1 | (h << 6 & 0xC0)) != (c1 & 0xFF) || (y2 | (h << 4 & 0xC0)) != (c2 & 0xFF) || (y3 | (h << 2 & 0xC0)) != (c3 & 0xFF)) {
            continue;
        }
        memcpy(blk + s * 512, buf + 12, 512);
        got |= 1u << s;
    }
    return got;
}

uint32_t gs_enc_nib(uint8_t *track, const uint8_t *nib, uint32_t n)
{
    BitW w(track);
    for (uint32_t i = 0; i < n; i++) {
        uint32_t run = 0;                                  // FFs from here on
        while (i + run < n && nib[i + run] == 0xFF && run < 64) {
            run++;
        }
        if (run >= 4) {
            for (uint32_t k = 0; k < run; k++) {
                w.put(k + 6 >= run ? 0x3FC : 0xFF, k + 6 >= run ? 10 : 8);         // six true sync bytes before the mark are enough: the track keeps its length
            }
            i += run - 1;
        } else if (nib[i] & 0x80) {
            w.b(nib[i]);
        }
    }
    return w.end();
}
