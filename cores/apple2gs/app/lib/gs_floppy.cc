// See gs_floppy.h.
#include "gs_floppy.h"
#include "gs_gcr.h"
#include "apple2gs_regs.h"
#include <stdio.h>
#include <string.h>

namespace {

enum Fmt { F_DO, F_PO, F_NIB, F_WOZ, F_35 };
const uint32_t NIB_TRACK = 6656, IDS = 160;

struct Drive {
    CoreFile *file;
    bool ro, asked_ro;
    Fmt fmt;
    uint32_t off;                                          // the image starts here in the file
    int tracks, sides;                                     // 5.25": tracks; 3.5": 1 or 2 sides
    uint8_t map[IDS];                                      // WOZ: track id -> entry, 0xFF nothing
    uint32_t where[IDS], bits[IDS];                        // WOZ: entry -> place in the file, length
    uint8_t dirty[IDS / 8];
    char name[56], path[200];
};
Drive g_d[FD_DRIVES];
const SvcIo *g_io;
CoreFs *g_fs;

struct Job { bool on; int d, next; };                      // a mount in parts: g_d[d] is filled, the drive not yet announced
Job g_job;
uint8_t g_mounted, g_wp, g_wseq_seen[FD_DRIVES], g_eject;
uint32_t g_quiet[FD_DRIVES], g_scan[FD_DRIVES];
bool g_live[FD_DRIVES];
alignas(4) uint8_t g_trk[GS_TRACK_BYTES], g_sec[2 * 12 * 512];

uint32_t le32(const uint8_t *p) { return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
uint32_t be32(const uint8_t *p) { return p[3] | (uint32_t)p[2] << 8 | (uint32_t)p[1] << 16 | (uint32_t)p[0] << 24; }
const char *base_of(const char *path) { const char *s = strrchr(path, '/'); return s ? s + 1 : path; }
bool ext_is(const char *path, const char *ext) { const size_t a = strlen(path), b = strlen(ext); return a >= b && !strcasecmp(path + a - b, ext); }
uint32_t slot(int d) { return A2GS_W_FD + (uint32_t)d * A2GS_FD_STRIDE; }
bool big(int d) { return d >= 2; }

void announce(int d, bool in)
{
    g_mounted = (uint8_t)(in ? g_mounted | 1u << d : g_mounted & ~(1u << d));
    g_wp = (uint8_t)(in && g_d[d].ro ? g_wp | 1u << d : g_wp & ~(1u << d));
    if (in) {
        g_io->wr(A2GS_FDD_WP, g_wp);
    }
    g_io->wr(A2GS_FDD_MOUNT, g_mounted);
}

void drop(int d)
{
    announce(d, false);
    if (g_d[d].file) {
        g_fs->close(g_d[d].file);
    }
    memset(&g_d[d], 0, sizeof(Drive));
    g_live[d] = false;
}

// ProDOS or DOS order? A .dsk file can hold either; a ProDOS volume shows its directory's header in block 2.
bool prodos_dir(const uint8_t *b) { return b[0] == 0 && b[1] == 0 && b[2] == 3 && b[3] == 0 && (b[4] & 0xF0) == 0xF0; }
Fmt sniff_dsk(CoreFile *f, uint32_t off)
{
    uint8_t b[8];
    // block 2 in a DOS ordered file: DOS sector 11 of track 0 (its first half)
    if (f->read(off + 11 * 256, b, sizeof(b)) && prodos_dir(b)) {
        return F_DO;
    }
    if (f->read(off + 2 * 512, b, sizeof(b)) && prodos_dir(b)) {
        return F_PO;
    }
    return F_DO;
}

int fail(char *msg, int n, const char *name, const char *why)
{
    snprintf(msg, (size_t)n, "%s: %s", name, why);
    return FD_FAIL;
}

int parse_woz(Drive &k, int d, char *msg, int n)
{
    uint8_t h[88];
    const uint64_t size = k.file->size();
    uint32_t pos = 12;
    bool info = false, tmap = false;
    const bool v2 = k.off == 2;
    k.off = 0;
    while (pos + 8 <= size && k.file->read(pos, h, 8)) {
        const uint32_t len = le32(h + 4), at = pos + 8;
        if (!memcmp(h, "INFO", 4) && len >= 40 && k.file->read(at, h, 40)) {
            info = true;
            if ((h[1] == 2) != big(d)) {
                return fail(msg, n, k.name, big(d) ? "this is a 5.25\" disk, put it into a 5.25\" drive" : "this is a 3.5\" disk, put it into a 3.5\" drive");
            }
            k.ro = k.ro || h[2] == 1;                      // the original was write protected
            if (!big(d)) {
                g_io->wr(A2GS_FDD_BT + (uint32_t)d, (h[0] >= 2 && h[39] >= 24 && h[39] <= 40) ? h[39] : 32);
            }
        } else if (!memcmp(h, "TMAP", 4) && len >= IDS && k.file->read(at, k.map, IDS)) {
            tmap = true;
        } else if (!memcmp(h, "TRKS", 4)) {
            for (uint32_t i = 0; i < IDS; i++) {
                k.bits[i] = 0;
                if (v2) {
                    if (!k.file->read(at + i * 8, h, 8)) {
                        return fail(msg, n, k.name, "the WOZ file is cut short");
                    }
                    k.where[i] = (uint32_t)(h[0] | h[1] << 8) * 512;
                    k.bits[i] = le32(h + 4);
                } else if ((i + 1) * NIB_TRACK <= len && k.file->read(at + i * NIB_TRACK + 6646, h, 4)) {
                    k.where[i] = at + i * NIB_TRACK;
                    k.bits[i] = (uint32_t)(h[2] | h[3] << 8);
                }
                if (k.bits[i] > GS_TRACK_BYTES * 8 - 8) {
                    return fail(msg, n, k.name, "a track of this WOZ file is too long");
                }
            }
        }
        pos = at + len;
    }
    return info && tmap ? FD_OK : fail(msg, n, k.name, "not a whole WOZ file");
}

// Opens the file and finds out what it is; the drive is not touched
int identify(Drive &k, int d, const char *path, bool ro, char *msg, int n)
{
    memset(&k, 0, sizeof(k));
    fs_short_name(k.name, sizeof(k.name) - 12, base_of(path));
    if (strlen(path) >= sizeof(k.path)) {
        return fail(msg, n, k.name, "the path is too long");
    }
    strcpy(k.path, path);
    k.file = g_fs->open(path, !ro);
    if (!k.file) {
        return fail(msg, n, k.name, "cannot open the file");
    }
    k.asked_ro = ro;
    k.ro = ro || !k.file->writable();
    uint8_t h[128];
    memset(h, 0, sizeof(h));
    const uint64_t whole = k.file->size();
    uint32_t len = fs_size32(whole);
    if (whole < 1024 || !k.file->read(0, h, sizeof(h))) {
        return fail(msg, n, k.name, "this is no disk image");
    }
    memset(k.map, 0xFF, sizeof(k.map));
    if (!memcmp(h, "WOZ1\xFF\n\r\n", 8) || !memcmp(h, "WOZ2\xFF\n\r\n", 8)) {
        k.fmt = F_WOZ;
        k.off = h[3] == '2' ? 2 : 1;
        return parse_woz(k, d, msg, n);
    }
    int order = -1;                                        // what the file itself says: 0 DOS, 1 ProDOS, 2 nibbles
    if (!memcmp(h, "2IMG", 4)) {
        k.off = le32(h + 24);
        const uint32_t dl = le32(h + 28);
        order = (int)le32(h + 12);
        k.ro = k.ro || (h[19] & 0x80);
        if (k.off < 52 || k.off >= len) {
            return fail(msg, n, k.name, "the 2MG header is damaged");
        }
        len = dl && dl <= len - k.off ? dl : len - k.off;
    } else if (h[0x52] == 1 && h[0x53] == 0 && h[0] > 0 && h[0] < 64 && be32(h + 0x40) + 84u <= len) {
        k.off = 84;                                        // DiskCopy 4.2: with a checksum over the data, so read only
        len = be32(h + 0x40);
        k.ro = true;
        order = 1;
    }
    if (len == 819200 || len == 409600) {
        k.fmt = F_35;
        k.sides = len == 819200 ? 2 : 1;
        return big(d) ? FD_OK : fail(msg, n, k.name, "this is a 3.5\" disk, put it into a 3.5\" drive");
    }
    if (order == 2 || (order < 0 && ext_is(path, ".nib"))) {
        k.fmt = F_NIB;
        k.tracks = (int)(len / NIB_TRACK);
    } else {
        k.fmt = order == 1 || (order < 0 && ext_is(path, ".po")) ? F_PO : order == 0 || ext_is(path, ".do") ? F_DO : sniff_dsk(k.file, k.off);
        k.tracks = len % 4096 ? 0 : (int)(len / 4096);
    }
    if (k.tracks < 35 || k.tracks > 40) {
        return fail(msg, n, k.name, len >= 1024 * 1024 ? "this size is no floppy disk: mount it as a hard disk" : "this size is no floppy disk");
    }
    return !big(d) ? FD_OK : fail(msg, n, k.name, "this is a 5.25\" disk, put it into a 5.25\" drive");
}

int units(const Drive &k) { return k.fmt == F_WOZ ? (int)IDS : k.fmt == F_35 ? 80 : k.tracks; }

// One track (3.5": one cylinder) into the DDR2
bool load_unit(int d, int t)
{
    Drive &k = g_d[d];
    const uint32_t s = slot(d);
    if (k.fmt == F_WOZ) {
        const uint32_t b = k.bits[t];
        if (!b) {
            return true;
        }
        memset(g_trk, 0, sizeof(g_trk));
        if (!k.file->read(k.where[t], g_trk, (b + 7) / 8)) {
            return false;
        }
        g_io->ddr_write(s + (uint32_t)t * GS_TRACK_BYTES, g_trk, ((b + 7) / 8 + 31) & ~15u);
        return true;
    }
    if (k.fmt == F_35) {
        for (int side = 0; side < 2; side++) {
            const uint32_t id = (uint32_t)(t * 2 + side);
            k.bits[id] = 0;
            if (side >= k.sides) {
                break;
            }
            if (!k.file->read(k.off + gs_block_35(t, side, k.sides) * 512, g_sec, (uint32_t)GS_SECT_35(t) * 512)) {
                return false;
            }
            k.bits[id] = gs_enc_35(g_trk, g_sec, t, side, k.sides);
            g_io->ddr_write(s + id * GS_TRACK_BYTES, g_trk, (k.bits[id] / 8 + 32) & ~15u);
        }
        return true;
    }
    if (k.fmt == F_NIB) {
        if (!k.file->read(k.off + (uint32_t)t * NIB_TRACK, g_sec, NIB_TRACK)) {
            return false;
        }
        k.bits[t] = gs_enc_nib(g_trk, g_sec, NIB_TRACK);
    } else {
        uint8_t *in = g_sec + 4096;
        if (!k.file->read(k.off + (uint32_t)t * 4096, in, 4096)) {
            return false;
        }
        for (int p = 0; p < 16; p++) {
            memcpy(g_sec + p * 256, in + (k.fmt == F_PO ? gs_skew_prodos(p) : gs_skew_dos(p)) * 256, 256);
        }
        k.bits[t] = gs_enc_525(g_trk, g_sec, 254, t);
    }
    g_io->ddr_write(s + (uint32_t)t * GS_TRACK_BYTES, g_trk, (k.bits[t] / 8 + 32) & ~15u);
    return true;
}

// Which of the stored tracks lies under head position `id` (-1 none)
int stored(const Drive &k, int id)
{
    if (k.fmt == F_WOZ) {
        return k.map[id] < IDS ? k.map[id] : -1;
    }
    if (k.fmt == F_35) {
        return id;
    }
    const int t = (id + 1) / 4;                            // a track is read from a quarter track beside it, too
    return (id + 1) % 4 != 3 && t < k.tracks ? t : -1;
}

void write_table(int d)
{
    const Drive &k = g_d[d];
    uint8_t *e = g_sec;
    memset(e, 0, 256 * 16);
    for (int id = 0; id < (int)IDS; id++) {
        const int t = stored(k, id);
        if (t < 0) {
            continue;
        }
        const uint32_t v[2] = { k.bits[t], (uint32_t)t * (GS_TRACK_BYTES / 16) };
        for (int i = 0; i < 8; i++) {
            e[id * 16 + i] = (uint8_t)(v[i / 4] >> (8 * (i & 3)));
        }
    }
    g_io->ddr_write(slot(d) + A2GS_FD_TABLE, e, 256 * 16);
}

// The gateware's list of written tracks is taken over into dirty[] (reading a byte clears it there)
void take_dirty(int d)
{
    for (int i = 0; i < (int)IDS / 8; i++) {
        g_io->wr(A2GS_FDD_DIRTY, (uint8_t)(d << 5 | i));
        for (int w = 0; w < 200 && !(g_io->rd(A2GS_FDD_STAT) & A2GS_FS_DQ); w++) {
        }
        g_d[d].dirty[i] |= g_io->rd(A2GS_FDD_DIRTY + 1);
    }
}

bool any_dirty(const Drive &k)
{
    for (uint8_t b : k.dirty) {
        if (b) {
            return true;
        }
    }
    return false;
}

// Track bits back into the file. True: the file has all of it. `lost`: sectors the image has no way to hold.
bool store_unit(int d, int id, int *lost)
{
    Drive &k = g_d[d];
    const int t = stored(k, id);
    if (t < 0 || !k.bits[t]) {
        return true;
    }
    const uint32_t nb = (k.bits[t] + 7) / 8;
    g_io->ddr_read(slot(d) + (uint32_t)t * GS_TRACK_BYTES, g_trk, (nb + 15) & ~15u);
    if (k.fmt == F_WOZ) {
        return k.file->write(k.where[t], g_trk, nb);
    }
    if (k.fmt == F_35) {
        const int cyl = id >> 1, side = id & 1, ns = GS_SECT_35(cyl);
        const uint32_t got = gs_dec_35(g_trk, k.bits[t], g_sec, cyl, side), at = k.off + gs_block_35(cyl, side, k.sides) * 512;
        if (got == (1u << ns) - 1) {
            return k.file->write(at, g_sec, (uint32_t)ns * 512);
        }
        for (int s = 0; s < ns; s++) {
            if (!(got >> s & 1)) {
                (*lost)++;
            } else if (!k.file->write(at + (uint32_t)s * 512, g_sec + s * 512, 512)) {
                return false;
            }
        }
        return true;
    }
    if (k.fmt == F_NIB) {
        uint32_t v = 0, n = 0, read = 0;
        while (n < NIB_TRACK) {
            const uint32_t q = read++ % k.bits[t];
            v = v << 1 | (uint32_t)(g_trk[q >> 3] >> (7 - (q & 7)) & 1);
            if ((v & 0x80) || read > 20 * k.bits[t]) {
                g_sec[n++] = (uint8_t)(v | 0x80);
                v = 0;
            }
        }
        return k.file->write(k.off + (uint32_t)t * NIB_TRACK, g_sec, NIB_TRACK);
    }
    const uint32_t got = gs_dec_525(g_trk, k.bits[t], g_sec, t);
    for (int p = 0; p < 16; p++) {
        if (!(got >> p & 1)) {
            (*lost)++;
        } else if (!k.file->write(k.off + (uint32_t)t * 4096 + (uint32_t)(k.fmt == F_PO ? gs_skew_prodos(p) : gs_skew_dos(p)) * 256, g_sec + p * 256, 256)) {
            return false;
        }
    }
    return true;
}

// final: nothing more comes (eject, quiet drive), so what does not decode is told and given up; otherwise such a track stays on the list
int flush(int d, bool final, char *msg, int n)
{
    Drive &k = g_d[d];
    if (!k.file || (g_job.on && g_job.d == d)) {
        return FD_OK;
    }
    take_dirty(d);
    if (!any_dirty(k)) {
        return FD_OK;
    }
    if (k.ro) {
        memset(k.dirty, 0, sizeof(k.dirty));
        return FD_OK;
    }
    int lost = 0, first = -1;
    for (int id = 0; id < (int)IDS; id++) {
        if (!(k.dirty[id / 8] >> (id % 8) & 1)) {
            continue;
        }
        k.dirty[id / 8] &= (uint8_t)~(1u << (id % 8));
        int l = 0;
        if (!store_unit(d, id, &l)) {
            k.dirty[id / 8] |= (uint8_t)(1u << (id % 8));
            snprintf(msg, (size_t)n, "%s: writing the disk back failed. It stays in the drive.", k.name);
            return FD_FAIL;
        }
        if (l && !final) {
            k.dirty[id / 8] |= (uint8_t)(1u << (id % 8));
        } else if (l) {
            lost += l;
            first = first < 0 ? id : first;
        }
    }
    if (k.fmt == F_WOZ) {                                  // the file's checksum: 0 = none, as the format allows
        const uint8_t z[4] = { 0, 0, 0, 0 };
        k.file->write(8, z, 4);
    }
    if (!k.file->sync()) {
        snprintf(msg, (size_t)n, "%s: writing the disk back failed. It stays in the drive.", k.name);
        return FD_FAIL;
    }
    if (lost) {
        snprintf(msg, (size_t)n, "%s: %d sectors from track %d on are written in a form this image cannot hold (use a .woz).", k.name, lost, big(d) ? first / 2 : (first + 1) / 4);
    }
    return FD_OK;
}

}  // namespace

void fd_setup(const SvcIo *io, CoreFs *fs)
{
    g_io = io;
    g_fs = fs;
}

void fd_cancel()
{
    if (g_job.on) {
        g_job.on = false;
        drop(g_job.d);
    }
}

int fd_mount(int d, const char *path, bool ro, bool step, int *pct, char *msg, int msglen)
{
    if (d < 0 || d >= FD_DRIVES || !g_io || !g_fs) {
        snprintf(msg, (size_t)msglen, "This machine has no such drive.");
        return FD_FAIL;
    }
    if (g_job.on && (g_job.d != d || strcmp(g_d[d].path, path))) {
        fd_cancel();
    }
    if (!g_job.on) {
        static Drive k;
        if (int rc = flush(d, true, msg, msglen)) {
            return rc;
        }
        if (int rc = identify(k, d, path, ro, msg, msglen)) {      // a file that is no disk leaves the old disk in the drive
            if (k.file) {
                g_fs->close(k.file);
            }
            return rc;
        }
        const uint8_t bt = g_io->rd(A2GS_FDD_BT + (uint32_t)(d & 1));
        drop(d);
        if (!big(d)) {
            g_io->wr(A2GS_FDD_BT + (uint32_t)d, k.fmt == F_WOZ ? bt : 32);
        }
        g_d[d] = k;
        g_job = { true, d, 0 };
    }
    Drive &k = g_d[d];
    const int all = units(k);
    for (int n = 0; g_job.next < all && (!step || n < 8); n++, g_job.next++) {
        if (!load_unit(d, g_job.next)) {
            fail(msg, msglen, k.name, "reading the file failed");
            fd_cancel();
            return FD_FAIL;
        }
    }
    if (pct) {
        *pct = g_job.next * 100 / all;
    }
    if (g_job.next < all) {
        return FD_MORE;
    }
    g_job.on = false;
    write_table(d);
    take_dirty(d);                                         // what the last disk left in the list
    memset(k.dirty, 0, sizeof(k.dirty));
    if (k.ro) {
        strcat(k.name, " (read only)");
    }
    announce(d, true);
    return FD_OK;
}

int fd_eject(int d, char *msg, int msglen)
{
    if (d < 0 || d >= FD_DRIVES || !g_io) {
        return FD_OK;
    }
    if (g_job.on && g_job.d == d) {
        fd_cancel();
    }
    if (int rc = flush(d, true, msg, msglen)) {
        return rc;
    }
    drop(d);
    return FD_OK;
}

int fd_flush_all(char *msg, int msglen)
{
    int rc = FD_OK;
    for (int d = 0; d < FD_DRIVES && g_io; d++) {
        if (flush(d, true, msg, msglen)) {
            rc = FD_FAIL;
        }
    }
    return rc;
}

bool fd_pending()
{
    for (int d = 0; d < FD_DRIVES; d++) {
        if (g_d[d].file && !g_d[d].ro && (g_live[d] || any_dirty(g_d[d]))) {
            return true;
        }
    }
    return false;
}

const char *fd_name(int d) { return d >= 0 && d < FD_DRIVES && g_d[d].file && !(g_job.on && g_job.d == d) ? g_d[d].name : 0; }

const char *fd_path(int d, bool *ro)
{
    if (!fd_name(d)) {
        return 0;
    }
    *ro = g_d[d].asked_ro;
    return g_d[d].path;
}

uint32_t fd_poll(uint32_t now, char *msg, int msglen)
{
    if (!g_io) {
        return 0;
    }
    const uint8_t st = g_io->rd(A2GS_FDD_STAT);
    const uint32_t ws = g_io->rd(A2GS_FDD_WSEQ) | (uint32_t)g_io->rd(A2GS_FDD_WSEQ + 1) << 8;
    uint32_t out = 0;
    for (int d = 0; d < FD_DRIVES; d++) {
        if (!g_d[d].file) {
            g_wseq_seen[d] = (uint8_t)(ws >> (4 * d) & 15);
            continue;
        }
        const uint8_t s = (uint8_t)(ws >> (4 * d) & 15);
        const bool motor = st >> d & 1;
        if (s != g_wseq_seen[d]) {                         // the counter has four bits, so it may stand on the old number after a write: the motor counts too
            g_wseq_seen[d] = s;
            g_quiet[d] = now;
            g_live[d] = true;
        }
        if (motor) {
            g_live[d] = true;
        }
        if (g_live[d] && now - g_quiet[d] >= 400 && now - g_scan[d] >= 700) {
            g_scan[d] = now;
            flush(d, !motor, msg, msglen);
            g_live[d] = motor;
        }
    }
    const uint8_t ej = (uint8_t)(st >> 5 & 3);
    for (int i = 0; i < 2; i++) {
        if ((ej ^ g_eject) >> i & 1) {
            g_eject ^= (uint8_t)(1 << i);
            if (g_d[2 + i].file && fd_eject(2 + i, msg, msglen) == FD_OK) {
                out |= 4u << i;
            }
        }
    }
    return out;
}
