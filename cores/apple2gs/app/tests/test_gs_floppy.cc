// The floppy engine against a model of the registers, the DDR2 window and the dirty map: every image format in, a machine's write back into the file, the refusals.
#include "gs_floppy.h"
#include "gs_gcr.h"
#include "apple2gs_regs.h"
#include <map>
#include <string>
#include <vector>
#include <stdio.h>
#include <stdlib.h>
static int bad, n;
static void ck(bool ok, const char *w) { n++; if (!ok) { bad++; printf("FAIL %s\n", w); } }
typedef std::vector<uint8_t> V;
struct MFile : CoreFile { V *v; bool rw; bool *broken; uint64_t size() { return v->size(); } bool writable() { return rw; }
    bool read(uint64_t o, void *b, uint32_t l) { if (o + l > v->size()) return false; memcpy(b, &(*v)[o], l); return true; }
    bool write(uint64_t o, const void *b, uint32_t l) { if (!rw || *broken || o + l > v->size()) return false; memcpy(&(*v)[o], b, l); return true; } bool sync() { return !*broken; } };
struct MFs : CoreFs { std::map<std::string, V> f; bool broken = false; int open_n = 0;
    int list(const char *, FsEntry *, int) { return -1; } bool stat(const char *p, uint64_t *s, bool *d) { auto i = f.find(p); if (i == f.end()) return false; *s = i->second.size(); *d = false; return true; }
    int load(const char *, void *, uint32_t) { return -1; } bool save(const char *, const void *, uint32_t) { return false; } bool remove(const char *) { return false; }
    CoreFile *open(const char *p, bool rw) { auto i = f.find(p); if (i == f.end()) return 0; MFile *m = new MFile; m->v = &i->second; m->rw = rw; m->broken = &broken; open_n++; return m; } void close(CoreFile *x) { open_n--; delete x; } };
static uint8_t reg[0x400], dm[128]; static V ddr(0x3000000);
static uint8_t rd(uint32_t a) { return a == A2GS_FDD_STAT ? reg[a] | A2GS_FS_DQ : reg[a]; }
static void wr(uint32_t a, uint8_t v) { reg[a] = v; if (a == A2GS_FDD_DIRTY) { reg[a + 1] = dm[v & 127]; dm[v & 127] = 0; } }
static void drd(uint32_t o, void *p, uint32_t l) { if (o + l > ddr.size()) { printf("FAIL ddr read %x\n", o); exit(1); } memcpy(p, &ddr[o], l); }
static void dwr(uint32_t o, const void *p, uint32_t l) { if (o + l > ddr.size() || (o & 15) || (l & 15)) { printf("FAIL ddr write %x %x\n", o, l); exit(1); } memcpy(&ddr[o], p, l); }
static uint32_t slot(int d) { return A2GS_W_FD + d * A2GS_FD_STRIDE; }
static uint32_t le(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
static uint8_t *track(int d, int id, uint32_t *bits) { const uint8_t *e = &ddr[slot(d) + A2GS_FD_TABLE + id * 16]; *bits = le(e); return &ddr[slot(d) + le(e + 4) * 16]; }
static void mark(int d, int id) { dm[d << 5 | id >> 3] |= (uint8_t)(1 << (id & 7)); reg[A2GS_FDD_WSEQ + d / 2] ^= (uint8_t)(1 << (4 * (d & 1))); }
int main()
{
    static SvcIo io; io.rd = rd; io.wr = wr; io.ddr_read = drd; io.ddr_write = dwr;
    MFs fs; char msg[200]; int pct; uint32_t now = 1000; auto pump = [&](int ms) { msg[0] = 0; uint32_t r = 0; for (int i = 0; i < ms / 16; i++) { now += 16; char m[200] = ""; r |= fd_poll(now, m, 200); if (m[0]) strcpy(msg, m); } return r; };
    V d5(143360), d3(819200); for (auto &b : d5) b = (uint8_t)rand(); for (auto &b : d3) b = (uint8_t)rand();
    fs.f["/u/a.dsk"] = d5; fs.f["/u/a.po"] = d5; fs.f["/u/b.po"] = d3; fs.f["/u/x.txt"] = V(5000, 65); fs.f["/u/hd.po"] = V(33553920, 0);
    fd_setup(&io, &fs);
    static uint8_t s[16384];
    // DOS order, in parts
    int rc, steps = 0; while ((rc = fd_mount(0, "/u/a.dsk", false, true, &pct, msg, 200)) == FD_MORE) { steps++; ck(!(reg[A2GS_FDD_MOUNT] & 1) && !fd_name(0), "not announced while loading"); }
    ck(rc == FD_OK && steps >= 3 && pct == 100 && reg[A2GS_FDD_MOUNT] == 1 && reg[A2GS_FDD_WP] == 0, "mount .dsk");
    bool all = true; for (int t = 0; t < 35; t++) for (int q = -1; q <= 1; q++) { if (t * 4 + q < 0) continue; uint32_t b; const uint8_t *p = track(0, t * 4 + q, &b); all = all && gs_dec_525(p, b, s, t) == 0xFFFF; for (int i = 0; i < 16; i++) all = all && !memcmp(s + i * 256, &d5[(t * 16 + gs_skew_dos(i)) * 256], 256); }
    ck(all, ".dsk tracks"); { uint32_t b; track(0, 2, &b); ck(b == 0, "between two tracks: nothing"); track(0, 140, &b); ck(b == 0, "past track 34: nothing"); }
    // the machine writes track 5, sector 3
    { uint32_t b; uint8_t *p = track(0, 20, &b); gs_dec_525(p, b, s, 5); memset(s + 3 * 256, 0xA5, 256); gs_enc_525(p, s, 254, 5); mark(0, 20); reg[A2GS_FDD_STAT] = 1; pump(200); ck(fs.f["/u/a.dsk"] == d5 && fd_pending(), "not written back at once"); pump(1500);
      memset(&d5[(5 * 16 + gs_skew_dos(3)) * 256], 0xA5, 256); ck(fs.f["/u/a.dsk"] == d5, "write back .dsk"); reg[A2GS_FDD_STAT] = 0; pump(2000); ck(!fd_pending(), "nothing pending"); }
    // a sector that does not decode: told once the motor is off, the others are saved
    { uint32_t b; uint8_t *p = track(0, 24, &b); gs_dec_525(p, b, s, 6); memset(s, 0x11, 4096); gs_enc_525(p, s, 254, 6); p[300] ^= 0xFF; mark(0, 24); reg[A2GS_FDD_STAT] = 1; pump(1500); ck(!msg[0], "quiet while the motor runs"); reg[A2GS_FDD_STAT] = 0; pump(2500); ck(strstr(msg, "1 sectors from track 6") != 0, "a lost sector is told");
      int same = 0; for (int i = 0; i < 16; i++) same += fs.f["/u/a.dsk"][(6 * 16 + i) * 256] == 0x11; ck(same >= 15, "the rest of the track is saved"); }
    // the counter stands on the old number after 16 bytes: the motor makes the scan
    { fs.f["/u/a.po"] = d5; ck(fd_mount(1, "/u/a.po", false, false, &pct, msg, 200) == FD_OK, "mount .po in drive 2"); uint32_t b; uint8_t *p = track(1, 0, &b); gs_dec_525(p, b, s, 0); ck(!memcmp(s + 2 * 256, &d5[1 * 256], 256), ".po order"); memset(s + 2 * 256, 0x77, 256); gs_enc_525(p, s, 254, 0); dm[1 << 5] |= 1; reg[A2GS_FDD_STAT] = 2; pump(1500); reg[A2GS_FDD_STAT] = 0; pump(1000); ck(fs.f["/u/a.po"][256] == 0x77, "write back without a counter step"); }
    // 3.5"
    ck(fd_mount(0, "/u/b.po", false, false, &pct, msg, 200) == FD_FAIL && strstr(msg, "3.5\" drive") && fd_name(0), "a 3.5\" disk is refused in a 5.25\" drive, the old one stays");
    ck(fd_mount(2, "/u/a.dsk", false, false, &pct, msg, 200) == FD_FAIL, "5.25\" in 3.5\"");
    ck(fd_mount(2, "/u/b.po", false, false, &pct, msg, 200) == FD_OK && (reg[A2GS_FDD_MOUNT] & 4), "mount 800 KB");
    all = true; for (int c = 0; c < 80; c++) for (int h = 0; h < 2; h++) { uint32_t b; const uint8_t *p = track(2, c * 2 + h, &b); all = all && gs_dec_35(p, b, s, c, h) == (1u << GS_SECT_35(c)) - 1 && !memcmp(s, &d3[gs_block_35(c, h, 2) * 512], GS_SECT_35(c) * 512); } ck(all, "800 KB tracks");
    { uint32_t b; uint8_t *p = track(2, 101, &b); gs_dec_35(p, b, s, 50, 1); memset(s + 512, 0x3C, 512); gs_enc_35(p, s, 50, 1, 2); mark(2, 101); memset(&d3[(gs_block_35(50, 1, 2) + 1) * 512], 0x3C, 512); fs.broken = true; pump(1500); ck(strstr(msg, "failed") && fd_pending(), "a failed write is told and kept"); ck(fd_eject(2, msg, 200) == FD_FAIL && fd_name(2), "and the disk stays"); fs.broken = false; ck(fd_eject(2, msg, 200) == FD_OK && fs.f["/u/b.po"] == d3 && !fd_name(2) && !(reg[A2GS_FDD_MOUNT] & 4), "eject writes back"); }
    // 2MG, locked, 400 KB
    { V m(64 + 409600 + 20); memcpy(&m[0], "2IMGtest", 8); m[8] = 64; m[12] = 1; m[24] = 64; m[29] = (uint8_t)(409600 >> 8); m[30] = (uint8_t)(409600 >> 16); m[19] = 0x80; for (int i = 0; i < 409600; i++) m[64 + i] = (uint8_t)(i / 512); fs.f["/u/c.2mg"] = m; ck(fd_mount(3, "/u/c.2mg", false, false, &pct, msg, 200) == FD_OK && (reg[A2GS_FDD_WP] & 8) && strstr(fd_name(3), "read only"), "locked 2MG");
      uint32_t b; const uint8_t *p = track(3, 158, &b); ck(gs_dec_35(p, b, s, 79, 0) == 0xFF && s[0] == (uint8_t)792, "400 KB last track"); track(3, 159, &b); ck(b == 0, "400 KB: no second side"); ck(fd_eject(3, msg, 200) == FD_OK, "eject"); }
    // the machine's own eject
    { fs.f["/u/b.po"] = d3; fd_mount(3, "/u/b.po", false, false, &pct, msg, 200); reg[A2GS_FDD_STAT] = 0x40; ck(pump(100) == 8 && !fd_name(3), "ejected by the machine"); }
    // WOZ 2, 5.25": three tracks; bits stay bits, the checksum goes
    { V w(3 * 512 + 3 * 13 * 512); memcpy(&w[0], "WOZ2\xFF\n\r\n\1\2\3\4", 12); memcpy(&w[12], "INFO", 4); w[16] = 60; w[20] = 2; w[21] = 1; w[20 + 39] = 30; memcpy(&w[80], "TMAP", 4); w[84] = 160; memset(&w[88], 0xFF, 160); for (int t = 0; t < 3; t++) for (int q = -1; q < 2; q++) if (t * 4 + q >= 0) w[88 + t * 4 + q] = (uint8_t)t; memcpy(&w[248], "TRKS", 4); { uint32_t l = w.size() - 256; memcpy(&w[252], &l, 4); }
      for (int t = 0; t < 3; t++) { memset(s, t + 1, 4096); uint32_t b = gs_enc_525(&w[(3 + 13 * t) * 512], s, 1, t); w[256 + t * 8] = (uint8_t)(3 + 13 * t); w[256 + t * 8 + 2] = 13; memcpy(&w[256 + t * 8 + 4], &b, 4); }
      fs.f["/u/w.woz"] = w; ck(fd_mount(0, "/u/w.woz", false, false, &pct, msg, 200) == FD_OK && reg[A2GS_FDD_BT] == 30, "mount WOZ, its bit cell"); uint32_t b; uint8_t *p = track(0, 9, &b); ck(gs_dec_525(p, b, s, 2) == 0xFFFF && s[5] == 3, "WOZ track"); memset(s, 0x99, 4096); gs_enc_525(p, s, 1, 2); mark(0, 8); ck(fd_flush_all(msg, 200) == FD_OK, "flush"); const V &x = fs.f["/u/w.woz"]; ck(!memcmp(&x[(3 + 26) * 512], p, b / 8) && le(&x[8]) == 0 && !memcmp(&x[0x600], &w[0x600], 13 * 512), "WOZ write back");
      ck(fd_mount(3, "/u/w.woz", false, false, &pct, msg, 200) == FD_FAIL, "5.25\" WOZ in a 3.5\" drive"); ck(fd_mount(0, "/u/a.dsk", true, false, &pct, msg, 200) == FD_OK && reg[A2GS_FDD_BT] == 32 && (reg[A2GS_FDD_WP] & 1), "read only mount, normal bit cell"); }
    // ProDOS order hidden in a .dsk
    { V q(143360); q[1024 + 2] = 3; q[1024 + 4] = 0xF5; q[256] = 0x42; fs.f["/u/p.dsk"] = q; fd_mount(1, "/u/p.dsk", false, false, &pct, msg, 200); uint32_t b; const uint8_t *p = track(1, 0, &b); gs_dec_525(p, b, s, 0); ck(s[2 * 256] == 0x42, "ProDOS order found in a .dsk"); }
    // NIB
    { V nb(232960); for (int t = 0; t < 35; t++) { static uint8_t tr[16384]; for (int i = 0; i < 4096; i++) s[i] = (uint8_t)(t + i / 256); uint32_t b = gs_enc_525(tr, s, 254, t), pos = 0; for (int i = 0; i < 6656; i++) { uint32_t v = 0; do { v = v << 1 | (tr[pos >> 3] >> (7 - (pos & 7)) & 1); pos = (pos + 1) % b; } while (!(v & 0x80)); nb[t * 6656 + i] = (uint8_t)v; } } fs.f["/u/n.nib"] = nb;
      ck(fd_mount(1, "/u/n.nib", false, false, &pct, msg, 200) == FD_OK, "mount .nib"); uint32_t b; uint8_t *p = track(1, 40, &b); ck(gs_dec_525(p, b, s, 10) == 0xFFFF && s[0] == 10, ".nib track"); mark(1, 40); fd_flush_all(msg, 200); ck(fd_mount(1, "/u/n.nib", false, false, &pct, msg, 200) == FD_OK, "again"); p = track(1, 40, &b); ck(gs_dec_525(p, b, s, 10) == 0xFFFF && s[0] == 10, ".nib written back reads the same"); }
    ck(fd_mount(0, "/u/x.txt", false, false, &pct, msg, 200) == FD_FAIL && fd_name(0), "a text file"); ck(fd_mount(2, "/u/hd.po", false, false, &pct, msg, 200) == FD_FAIL && strstr(msg, "hard disk"), "a hard disk image");
    ck(fd_mount(0, "/u/none.dsk", false, false, &pct, msg, 200) == FD_FAIL, "no such file"); fd_mount(2, "/u/b.po", false, true, &pct, msg, 200); fd_cancel(); ck(!fd_name(2), "cancel");
    for (int d = 0; d < 4; d++) fd_eject(d, msg, 200);
    ck(fs.open_n == 0, "no file left open");
    printf("%s test_gs_floppy: %d checks, %d failed\n", bad ? "FAIL" : "PASS", n, bad); return bad != 0;
}
