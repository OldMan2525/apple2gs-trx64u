// System bench of the Apple IIgs core: gs_top on a DDR2 model, driven the way the application drives it (registers, DDR2 images, the disk mailbox).
//   sim --rom <file> [--rom1] [--speed n] [--ram n] [--frames n] [--shot f,f,..] [--out dir] [--hd img] [--d525 img] [--d35 img] [--type frame:text] [--lat n] [--cfg1 n] [--wav file] [--check]
// --check: the bench's own test ROM (testrom.s): its results are read out of the machine's memory and compared.
#include "gs_trace.h"
#include "Vsim_top.h"
#include "Vsim_top___024root.h"
#include "verilated.h"
#include "gs_gcr.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <deque>
#include <zlib.h>
typedef unsigned char u8;
static Vsim_top *t;
static std::vector<u8> ddr(0x3000000, 0);               // window offset 0 = DDR2 0x01000000
static uint64_t now_ps = 0;
static int lat = 14;
static uint32_t rnd = 12345;
static uint32_t rr() { rnd = rnd * 1103515245 + 12345; return rnd >> 16; }
// ---- clocks
struct Clk { uint64_t next, half; CData *sig; };
static std::vector<Clk> clks;
struct Rd { uint64_t t; u8 d[16]; };
static std::deque<Rd> rq; static uint64_t uitick = 0;
static std::vector<int16_t> wav; static int asc = 0;
static std::vector<u8> hd; static bool hd_on = false; static uint64_t hd_due = 0; static int hdr = 0, hdw = 0;
static void ui_pre(bool &cr, bool &er, u8 rd[16], bool &rv)
{   // sampled before the edge: commands that are taken at it
    if (t->c_en && t->c_rdy) {
        const uint64_t a = ((uint64_t)t->c_addr << 1) - 0x01000000;
        if (a + 16 > ddr.size()) { printf("DDR2 address out of range %llx\n", (unsigned long long)a); exit(1); }
        if (t->c_cmd == 0) { for (int i = 0; i < 16; i++) if (!(t->c_wdf_mask >> i & 1)) ddr[a + i] = (u8)(t->c_wdf_data[i / 4] >> (8 * (i & 3))); }
        else { Rd r; r.t = uitick + lat + (rr() & 7); if (!rq.empty() && r.t <= rq.back().t) r.t = rq.back().t + 1; memcpy(r.d, &ddr[a], 16); rq.push_back(r); }
    }
    if (t->e_en && t->e_rdy) {
        const uint64_t a = ((uint64_t)t->e_addr << 1) - 0x01000000;
        if (a + 16 > ddr.size()) { printf("frame address out of range\n"); exit(1); }
        for (int i = 0; i < 16; i++) ddr[a + i] = (u8)(t->e_wdf_data[i / 4] >> (8 * (i & 3)));
    }
    rv = false;
    if (!rq.empty() && rq.front().t <= uitick) { memcpy(rd, rq.front().d, 16); rv = true; rq.pop_front(); }
    cr = (rr() & 7) != 0; er = (rr() & 3) != 0; uitick++;
}
static void step()
{
    size_t b = 0;
    for (size_t i = 1; i < clks.size(); i++) if (clks[i].next < clks[b].next) b = i;
    Clk &c = clks[b]; now_ps = c.next; c.next += c.half;
    const bool rise = !*c.sig;
    bool cr = false, er = false, rv = false; u8 rd[16];
    const bool uie = rise && c.sig == &t->ui, me = rise && c.sig == &t->mclk;
    if (uie) ui_pre(cr, er, rd, rv);
    *c.sig = rise; t->eval();
    if (uie) { t->c_rdy = cr; t->e_rdy = er; t->c_rd_valid = rv; if (rv) memcpy(&t->c_rd_data[0], rd, 16); t->eval(); }
    if (me) { if (t->ase) { wav.push_back((int16_t)((int32_t)(t->al << 8) >> 16)); wav.push_back((int16_t)((int32_t)(t->ar << 8) >> 16)); } t->ase = ++asc == 256; if (asc == 256) asc = 0; t->eval(); }
}
static void cpu_edges(int n) { while (n) { const bool was = t->cpu; step(); if (!was && t->cpu) n--; } }
static void wr(uint32_t a, uint32_t v) { t->cw_we = 1; t->cw_addr = a; t->cw_wdata = (u8)v; cpu_edges(1); t->cw_we = 0; cpu_edges(12); }
static u8 rd(uint32_t a) { t->cw_re = 1; t->cw_addr = a; cpu_edges(1); t->cw_re = 0; cpu_edges(2); return t->cw_rdata; }
static void wr32(uint32_t a, uint32_t v) { for (int i = 0; i < 4; i++) wr(a + i, v >> (8 * i)); }
static std::vector<u8> load(const std::string &p) { FILE *f = fopen(p.c_str(), "rb"); if (!f) { printf("cannot open %s\n", p.c_str()); exit(1); } std::vector<u8> v; u8 b[65536]; size_t n; while ((n = fread(b, 1, sizeof b, f)) > 0) v.insert(v.end(), b, b + n); fclose(f); return v; }
static void png(const std::string &p, const u8 *fb)
{
    const int W = 704, H = 480; std::vector<u8> raw;
    for (int y = 0; y < H; y++) { raw.push_back(0); for (int x = 0; x < W; x++) { const u8 *q = fb + (y / 2) * 1408 + x * 2; int v = q[0] | q[1] << 8; raw.push_back((u8)((v >> 11) * 255 / 31)); raw.push_back((u8)((v >> 5 & 63) * 255 / 63)); raw.push_back((u8)((v & 31) * 255 / 31)); } }
    std::vector<u8> z(compressBound(raw.size())); uLongf zn = z.size(); compress2(z.data(), &zn, raw.data(), raw.size(), 6);
    FILE *f = fopen(p.c_str(), "wb"); if (!f) { printf("cannot write %s\n", p.c_str()); exit(1); } fwrite("\x89PNG\r\n\x1a\n", 1, 8, f);
    auto be = [](std::vector<u8> &o, uint32_t v) { for (int i = 3; i >= 0; i--) o.push_back((u8)(v >> (8 * i))); };
    auto chunk = [&](const char *ty, const std::vector<u8> &d) { std::vector<u8> o; be(o, d.size()); std::vector<u8> c(ty, ty + 4); c.insert(c.end(), d.begin(), d.end()); o.insert(o.end(), c.begin(), c.end()); be(o, crc32(0, c.data(), c.size())); fwrite(o.data(), 1, o.size(), f); };
    std::vector<u8> h; be(h, W); be(h, H); h.push_back(8); h.push_back(2); h.push_back(0); h.push_back(0); h.push_back(0); chunk("IHDR", h);
    chunk("IDAT", std::vector<u8>(z.begin(), z.begin() + zn)); chunk("IEND", {}); fclose(f);
}
static void track_table(int d, int id, uint32_t bits, uint32_t line) { u8 *e = &ddr[0x1000000 + d * 0x400000 + 0x3F0000 + id * 16]; memset(e, 0, 16); memcpy(e, &bits, 4); memcpy(e + 4, &line, 4); }
static void put525(int d, const std::vector<u8> &img, bool po)
{
    u8 *slot = &ddr[0x1000000 + d * 0x400000];
    for (int tr = 0; tr < 35; tr++) {
        u8 sec[4096]; for (int p = 0; p < 16; p++) memcpy(sec + p * 256, &img[(tr * 16 + (po ? gs_skew_prodos(p) : gs_skew_dos(p))) * 256], 256);
        const uint32_t b = gs_enc_525(slot + tr * 16384, sec, 254, tr);
        for (int q = -1; q <= 1; q++) if (tr * 4 + q >= 0) track_table(d, tr * 4 + q, b, tr * 1024);
    }
}
static void put35(int d, const std::vector<u8> &img)
{
    u8 *slot = &ddr[0x1000000 + d * 0x400000];
    for (int c = 0; c < 80; c++) for (int s = 0; s < 2; s++) { const uint32_t b = gs_enc_35(slot + (c * 2 + s) * 16384, &img[gs_block_35(c, s, 2) * 512], c, s, 2); track_table(d, c * 2 + s, b, (c * 2 + s) * 1024); }
}
static void mailbox()
{
    static u8 lastst = 0;
    const u8 st = rd(0x1A0); if (!(st & 1)) { lastst = 0; return; } if (st == lastst) return;
    uint32_t lba = 0; for (int i = 0; i < 4; i++) lba |= (uint32_t)rd(0x1A4 + i) << (8 * i);
    if ((uint64_t)lba * 512 + 512 <= hd.size()) { if (st & 2) { memcpy(&hd[lba * 512ull], &ddr[0x880000], 512); hdw++; } else { memcpy(&ddr[0x880000], &hd[lba * 512ull], 512); hdr++; } }
    lastst = st; wr(0x1A8, st & 0xF0);
}
int main(int argc, char **argv)
{
    std::string rom, out = ".", hdp, p525, p35, typ, wavp; bool rom1 = false, check = false; int speed = 0, ram = 0, frames = 60, cfg1 = 0, typef = 0; std::vector<int> shots; int halt_at = -1; bool trace = false; std::string memout; static GsTrace tr; static GsPath pa; bool oldorder = false; double reset_at = -1;
    for (int i = 1; i < argc; i++) { std::string a = argv[i]; auto nx = [&]() { return std::string(argv[++i]); };
        if (a == "--rom") rom = nx(); else if (a == "--rom1") rom1 = true; else if (a == "--speed") speed = atoi(argv[++i]); else if (a == "--ram") ram = atoi(argv[++i]); else if (a == "--frames") frames = atoi(argv[++i]);
        else if (a == "--out") out = nx(); else if (a == "--hd") hdp = nx(); else if (a == "--d525") p525 = nx(); else if (a == "--d35") p35 = nx(); else if (a == "--lat") lat = atoi(argv[++i]); else if (a == "--cfg1") cfg1 = strtol(argv[++i], 0, 0);
        else if (a == "--wav") wavp = nx(); else if (a == "--check") check = true; else if (a == "--trace") trace = true; else if (a == "--memout") memout = nx(); else if (a == "--oldorder") oldorder = true; else if (a == "--reset-at") reset_at = atof(argv[++i]); else if (a == "--halt") halt_at = atoi(argv[++i]);
        else if (a == "--shot") { std::string s = nx(); for (char *q = strtok(&s[0], ","); q; q = strtok(0, ",")) shots.push_back(atoi(q)); }
        else if (a == "--type") { std::string s = nx(); size_t k = s.find(':'); typef = atoi(s.c_str()); typ = s.substr(k + 1); } else { printf("unknown %s\n", a.c_str()); return 2; } }
    t = new Vsim_top;
    t->rreq = 1; if (check) t->joy2 = 9;                      // --check: the first stick right and up
                                                             // the host holds the machine from power-up; the application lets go last (hook_release)
    clks = { { 17460, 17460, &t->c28 }, { 6667, 6667, &t->ui }, { 21000, 21000, &t->cpu }, { 15860, 31720, &t->sys }, { 40690, 40690, &t->mclk } };
    t->eval();
    // ---- what the application does at the start: ROM into the DDR2 while the machine is held, disks, settings, release
    std::vector<u8> r = load(rom); if (r.size() == 32768) { std::vector<u8> f(262144, 0xFF); std::copy(r.begin(), r.end(), f.begin() + 0x38000); r = f; }
    std::copy(r.begin(), r.end(), ddr.begin() + (rom1 ? 0x840000 : 0x800000));
    for (size_t i = 0; i < 0x800000; i++) ddr[i] = (u8)rr();
    printf("ID %c%c%c%c\n", rd(0), rd(1), rd(2), rd(3));
    const int r1 = rom1 ? 0x40 : 0; wr(0xA0, 0x03 | r1); wr(0xA1, (speed & 7) | 0x10); wr(0xA2, cfg1 | ram);
    wr32(0x110, 1798286400u);
    int fdd = 0;
    if (check) {                                              // made-up disks: every sector tells its place
        std::vector<u8> d5(143360), d3(819200); for (size_t i = 0; i < d5.size(); i++) d5[i] = (u8)(i >> 8 ^ i); for (size_t i = 0; i < d3.size(); i++) d3[i] = (u8)(i >> 9 ^ i * 3);
        put525(0, d5, false); put35(2, d3); fdd = 5; hd.resize(1 << 20); for (size_t i = 0; i < hd.size(); i++) hd[i] = (u8)(i >> 9 ^ i * 7); hd_on = true;
    }
    auto strip = [](std::vector<u8> v) { if (v.size() > 64 && !memcmp(v.data(), "2IMG", 4)) { uint32_t o = v[24] | v[25] << 8 | v[26] << 16, n = v[28] | v[29] << 8 | v[30] << 16 | v[31] << 24; return std::vector<u8>(v.begin() + o, n ? v.begin() + o + n : v.end()); } return v; };
    if (!hdp.empty()) { hd = strip(load(hdp)); hd_on = true; }
    if (!p525.empty()) { put525(0, strip(load(p525)), p525.find(".po") != std::string::npos); fdd |= 1; }
    if (!p35.empty()) { put35(2, strip(load(p35))); fdd |= 4; }
    if (hd_on) { wr32(0x184, hd.size() / 512); wr(0x180, 1); }
    wr(0x101, 0); wr(0x100, fdd);
    cpu_edges(400);
    wr(0xA0, 0x10 | 0x03 | r1); cpu_edges(100);
    if (oldorder) { wr(0xA0, 0x10 | r1); cpu_edges(50000); t->rreq = 0; } else { t->rreq = 0; cpu_edges(20000); wr(0xA0, 0x10 | r1); }    // the application lets the host's line go first; --oldorder: last (2026-12-27)
    // ---- run
    u8 seq = rd(0xC1); int f = 0, tk = 0; uint64_t kt = 0; const uint64_t t0 = now_ps;
    while (f < frames) {
        cpu_edges(trace && f < 24 ? 20 : 300); if (hd_on) mailbox();
        if (reset_at >= 0 && (now_ps - t0) / 1e9 >= reset_at) { reset_at = -1; t->rreq = 1; cpu_edges(5000); t->rreq = 0; printf("host reset during the start\n"); }
        if (trace) { const uint32_t a0 = rd(0xB0); const uint32_t a1 = rd(0xB1); pa.add((uint32_t)((now_ps - t0) / 1000000000ull), a0 | a1 << 8 | (uint32_t)rd(0xB2) << 16, rd(0xB4)); tr.add((uint32_t)((now_ps - t0) / 1000000000ull), a0 | a1 << 8 | (uint32_t)rd(0xB2) << 16); if (f % 60 == 59) tr.clear_hot(); }
        const u8 s = rd(0xC1);
        if (s != seq) {
            seq = s; f++; const u8 l = rd(0xC0);
            for (int q : shots) if (q == f) { char n[64]; snprintf(n, sizeof n, "/f%04d.png", f); png(out + n, &ddr[0x900000 + (l & 3) * 0x100000]); }
            if (f == halt_at) { t->halt = 1; int k = 0; while (!t->halted && k++ < 200000) step(); cpu_edges(200); const uint32_t pc = rd(0xB0) | rd(0xB1) << 8 | rd(0xB2) << 16; cpu_edges(20000); const uint32_t pc2 = rd(0xB0) | rd(0xB1) << 8 | rd(0xB2) << 16; printf("%s halt: halted %d after %d steps, PC %06x then %06x\n", t->halted && pc == pc2 ? "PASS" : "FAIL", t->halted, k, pc, pc2); t->halt = 0; }
        }
        if (!typ.empty() && f >= typef && tk < (int)typ.size() * 2 && now_ps - kt > 40000000000ull) {           // 40 ms down, 40 ms up on the C64 matrix
            static const char *km = "\b\r\x01\x02\x03\x04\x05\x06" "3wa4zse\x07" "5rd6cftx" "7yg8bhuv" "9ij0mkon" "+pl-.:@," "\x08*;\x09\x0a=^/" "1\x0b\x0c" "2 \x0dq\x0e";
            kt = now_ps; const char c = typ[tk / 2]; const char lc = (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c; const char *q = strchr(km, lc);
            t->keys = 0; if (!(tk & 1) && q) { t->keys |= 1ull << (q - km); if (lc != c) t->keys |= 1ull << 15; }
            if (c == '"') t->keys = (tk & 1) ? 0 : (1ull << 59 | 1ull << 15);
            tk++;
        }
    }
    const double ms = (now_ps - t0) / 1e9;
    uint32_t miss = 0; for (int i = 0; i < 4; i++) miss |= (uint32_t)rd(0xB4 + i) << (8 * i);
    printf("%d frames in %.1f ms (%.2f Hz), %u cache misses, disk %d read %d written, frame overruns %d, PC %02x%02x%02x\n", f, ms, f * 1000.0 / ms, miss, hdr, hdw, rd(0xC2) | rd(0xC3) << 8, rd(0xB2), rd(0xB1), rd(0xB0));
    if (trace) { static char o[12000]; tr.text(o, sizeof o); static char o2[24000]; pa.text(o2, sizeof o2); FILE *w = fopen((out + "/trace.txt").c_str(), "w"); uint32_t sum = 0; for (u8 b : r) sum = (sum << 1 | sum >> 31) + b; fprintf(w, "ROM sum %08X\n", sum); fputs(o2, w); fputs(o, w); fclose(w); printf("stack 01F0:"); for (int i = 0x1F0; i < 0x200; i++) printf(" %02X", ddr[i]); printf("\n"); printf("trace written\n"); }
    if (!memout.empty()) { FILE *w = fopen(memout.c_str(), "wb"); fwrite(&ddr[0], 1, 65536, w); fclose(w); }          // bank 0 as the machine left it
    if (!wavp.empty()) { FILE *w = fopen(wavp.c_str(), "wb"); uint32_t n = wav.size() * 2, v; auto p4 = [&](uint32_t x) { fwrite(&x, 4, 1, w); }; auto p2 = [&](uint16_t x) { fwrite(&x, 2, 1, w); }; (void)v; fwrite("RIFF", 1, 4, w); p4(n + 36); fwrite("WAVEfmt ", 1, 8, w); p4(16); p2(1); p2(2); p4(48000); p4(192000); p2(4); p2(16); fwrite("data", 1, 4, w); p4(n); fwrite(wav.data(), 2, wav.size(), w); fclose(w); }
    if (check) {
        int bad = 0; const u8 *m = &ddr[0]; static const char *nm[] = { "", "memory", "shadowing", "speed loop", "block move", "hard disk", "5.25\" address field", "3.5\" address field", "DOC", "5.25\" write", "stick", "empty hard disk" };
        printf("stage %d\n", m[0x300]);
        for (int i = 1; i <= 11; i++) { const bool ok = m[0x300 + i] == 1; bad += !ok; printf("%s %d %s (%02x)\n", ok ? "PASS" : "FAIL", i, nm[i], m[0x300 + i]); }
        const int loops = m[0x310] | m[0x311] << 8; printf("speed: %d loops of 61 copies in a picture = %.2f MHz\n", loops, loops * (61 * 16 + 20) / 0.0128 / 1e6);
        printf("disk: %02x data %02x, 5.25 vol %d track %d sector %d, 3.5 track nibble %02x sector nibble %02x\n", m[0x312], m[0x313], m[0x314], m[0x315], m[0x316], m[0x317], m[0x318]);
        bool same = !memcmp(&hd[2 * 512], &hd[9 * 512], 512); printf("%s block 9 = block 2 on the disk\n", same ? "PASS" : "FAIL"); bad += !same;
        for (int d = 0; d < 4; d++) {                         // the dirty map: only the track that was written, and clear once it was read
            int nset = 0, first = -1, again = 0; for (int k = 0; k < 32; k++) { wr(0x106, d << 5 | k); cpu_edges(60); u8 b = rd(0x107); wr(0x106, d << 5 | k); cpu_edges(60); again |= rd(0x107); for (int q = 0; q < 8; q++) if (b >> q & 1) { nset++; if (first < 0) first = k * 8 + q; } }
            const bool ok = (d == 0 || d == 2) ? nset == 1 && first == 0 && !again : nset == 0; bad += !ok; printf("%s drive %d: %d written tracks, first %d\n", ok ? "PASS" : "FAIL", d, nset, first);
        }
        printf("stick: %d %d\n", m[0x30D], m[0x30E]);
        { const u8 *q = &ddr[0x1800000]; std::vector<u8> by; u8 v = 0; int run = 0, best = 0;    // the bytes as a drive reads them: each one the next of the 64
          static const u8 g[] = { 0x96,0x97,0x9A,0x9B,0x9D,0x9E,0x9F,0xA6,0xA7,0xAB,0xAC,0xAD,0xAE,0xAF,0xB2,0xB3,0xB4,0xB5,0xB6,0xB7,0xB9,0xBA,0xBB,0xBC,0xBD,0xBE,0xBF,0xCB,0xCD,0xCE,0xCF,0xD3,
                                  0xD6,0xD7,0xD9,0xDA,0xDB,0xDC,0xDD,0xDE,0xDF,0xE5,0xE6,0xE7,0xE9,0xEA,0xEB,0xEC,0xED,0xEE,0xEF,0xF2,0xF3,0xF4,0xF5,0xF6,0xF7,0xF9,0xFA,0xFB,0xFC,0xFD,0xFE,0xFF };
          for (int off = 0; off < 8; off++) { run = 0; int last = -1; for (int k = 0; k < 9400; k++) { int x = 0; for (int b = 0; b < 8; b++) { const int p = k * 8 + off + b; x = x << 1 | (q[p >> 3] >> (7 - (p & 7)) & 1); }
              int n = -1; for (int m2 = 0; m2 < 64; m2++) if (g[m2] == x) n = m2; run = n >= 0 && (last < 0 || n == (last + 1) % 64) ? run + 1 : 0; last = n; best = std::max(best, run); } }
          const bool ok = best >= 1530; bad += !ok; printf("%s 3.5\" write: %d of 1536 bytes in a row\n", ok ? "PASS" : "FAIL", best); }
        { u8 sec[4096]; uint32_t g = gs_dec_525(&ddr[0x1000000], GS_BITS_525, sec, 0); int ns = __builtin_popcount(g); const bool ok = ns >= 14 && ns < 16; bad += !ok; printf("%s track 0 in the DDR2 after the write: %d sectors left\n", ok ? "PASS" : "FAIL", ns); }
        { const u8 *q = &ddr[0x1000000]; uint32_t w = 0; int k = 0, n = 0; auto bit = [&](int i) { i %= GS_BITS_525; return q[i >> 3] >> (7 - (i & 7)) & 1; };         // the field itself in the DDR2
          for (int i = 0; i < (int)GS_BITS_525 && !k; i++) { w = (w << 1 | bit(i)) & 0xFFFFFF; if (w == 0xD5AAB5) k = i + 1; }
          printf("written field at bit %d:", k); for (; k && n < 200; k += 8, n++) { int v = 0; for (int b = 0; b < 8; b++) v = v << 1 | bit(k + b); if (n < 24) printf(" %02x", v); if (n > 150) break; } printf("\n"); }
        int pk = 0; for (int16_t x : wav) pk = std::max(pk, abs(x)); printf("%s sound, peak %d\n", pk > 500 ? "PASS" : "FAIL", pk); bad += pk <= 500;
        if (!typ.empty()) { std::string got((const char *)m + 0x380, typ.size()); std::string want = typ; for (char &c : want) { if (c == '\r') c = 13; } printf("%s keyboard: typed '%s', machine read '%s'\n", got == want ? "PASS" : "FAIL", typ.c_str(), got.c_str()); bad += got != want; }
        printf("%s system bench\n", bad ? "FAIL" : "PASS"); return bad != 0;
    }
    return 0;
}
