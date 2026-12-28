// The code of the Apple IIgs core's application: a library whose export `corehooks` the core's description (desc.toml, [core] hooks) names; the menu, the settings and the registers they are
// bits of are data there. Here: ROMs into the DDR2, the hold and release of the machine, the clock, the battery RAM's file, the floppy drives (gs_floppy.cc), 2MG hard disk images.
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include "libapi.h"
#include "libfmt.h"
#include "core_hooks.h"
#include "ctx.h"
#include "engines.h"
#include "sectors.h"
#include "picture.h"
#include "video.h"
#include "regset.h"
#include "newfile.h"
#include "apple2gs_regs.h"
#include "gs_floppy.h"
#include "gs_hdfs.h"

namespace {

const LibApi *g_api;
CoreCtx *g_c;                                              // the application's one context, known from the first operation on (the ROMs' put operations run before anything else)

struct State {
    uint32_t have03, have01;                               // bytes in the DDR2, 0 = not there
    int want;                                              // the setting "ROM version": 0 = ROM 03, 1 = ROM 01
    bool nv_done;                                          // the battery RAM was loaded from its file
    uint8_t nv_seq;
    bool nv_wait;
    uint32_t nv_at;
    uint8_t hdd_ro;
    int floppy;                                            // "Start from a floppy": 1 = for the next start, 2 = that start is under way
    uint32_t floppy_at;
    uint32_t log_at;
    bool dirty_told;
} g;

const SvcIo &io() { return *g_api->io; }

void setup(CoreCtx *c)
{
    if (g_c != c) {
        g_c = c;
        c->fs = gs_hdfs(c->fs);                            // 2MG and DiskCopy hard disk images: the header is hidden from the sector engine
        fd_setup(g_api->io, c->fs);
        g.nv_seq = io().rd(A2GS_NV_SEQ);
    }
}

int say(OpOut &o, const char *text) { snprintf(o.msg, o.msglen, "%s", text); return OPE_FAILED; }

// ---- ROMs ------------------------------------------------------------------------------------------------------------------------------------------------------
// The ROM 03 as two chips read out of the board: the second one's halves are swapped (upstream roms/Makefile). Both ROMs start at xx62 (reset vector $FA62 in the last bank).
bool vector_ok(const uint8_t *bank) { return bank[0xFFFD] >= 0xC1 && bank[0xFFFC] == 0x62; }

int put_checked(uint32_t off, const uint8_t *p, uint32_t n, OpOut &o)
{
    static uint8_t back[4096];
    for (uint32_t i = 0; i < n; i += sizeof(back)) {
        io().ddr_write(off + i, p + i, sizeof(back));
    }
    for (uint32_t i = 0; i < n; i += sizeof(back)) {
        io().ddr_read(off + i, back, sizeof(back));
        if (memcmp(back, p + i, sizeof(back))) {
            return say(o, "The ROM did not reach the core's memory (it reads back differently).");
        }
    }
    return OPE_OK;
}

int op_put_rom03(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    setup(c);
    if (a.len(0) != 0x40000) {
        return say(o, "ROM 03: 262144 bytes expected");
    }
    const uint8_t *p = a.p(0);
    int rc;
    if (!vector_ok(p + 0x30000) && vector_ok(p + 0x20000)) {               // the second chip as it was read out
        rc = put_checked(A2GS_W_ROM03, p, 0x20000, o);
        rc = rc ? rc : put_checked(A2GS_W_ROM03 + 0x20000, p + 0x30000, 0x10000, o);
        rc = rc ? rc : put_checked(A2GS_W_ROM03 + 0x30000, p + 0x20000, 0x10000, o);
    } else {
        rc = put_checked(A2GS_W_ROM03, p, 0x40000, o);
    }
    g.have03 = rc ? 0 : 0x40000;
    return rc;
}

int op_put_rom01(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    setup(c);
    if (a.len(0) != 0x20000) {
        return say(o, "ROM 01: 131072 bytes expected");
    }
    const int rc = put_checked(A2GS_W_ROM01, a.p(0), 0x20000, o);
    g.have01 = rc ? 0 : 0x20000;
    return rc;
}

// The ADB microcontroller's own ROM (4 KB), optional: a few programs read it. Without it the core answers from what it knows.
int op_put_adb(CoreCtx *c, const OpArgs &a, OpOut &)
{
    setup(c);
    io().wr(A2GS_AROM_ADDR, 0);
    io().wr(A2GS_AROM_ADDR + 1, 0);
    for (uint32_t i = 0; i < a.len(0) && i < 4096; i++) {
        io().wr(A2GS_AROM_DATA, a.p(0)[i]);
    }
    return OPE_OK;
}

int op_set_rom(CoreCtx *c, const OpArgs &a, OpOut &)
{
    setup(c);
    g.want = a.i(0);
    return OPE_OK;
}

bool use_rom01() { return g.want ? g.have01 != 0 : !g.have03 && g.have01; }
uint8_t ctrl(int bits) { return (uint8_t)(bits | (use_rom01() ? A2GS_CTRL_ROM01 : 0) | (g.floppy ? A2GS_CTRL_FLOPPY : 0)); }

// ---- clock and battery RAM --------------------------------------------------------------------------------------------------------------------------------------
void clock_set()
{
    uint8_t t[6];                                          // year - 2000, month, day, hour, minute, second
    if (!g_api->sys->wall_time(t) || t[1] < 1 || t[1] > 12 || t[2] < 1) {
        return;                                            // no time: the machine's clock runs on from where it is
    }
    static const uint16_t before[12] = { 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334 };
    const uint32_t y = 2000u + t[0], leaps = (y - 1969) / 4 + ((y % 4 == 0 && t[1] > 2) ? 1 : 0);        // 1970 .. 2099
    const uint32_t days = (y - 1970) * 365 + leaps + before[t[1] - 1] + t[2] - 1;
    const uint32_t s = days * 86400u + t[3] * 3600u + t[4] * 60u + t[5];
    for (int i = 0; i < 4; i++) {
        io().wr(A2GS_CLOCK + (uint32_t)i, (uint8_t)(s >> (8 * i)));
    }
}

bool nv_path(char *path, int n)
{
    char dir[200];
    if (!g_api->ctx->core_folder(nullptr, dir, sizeof(dir))) {
        return false;
    }
    snprintf(path, (size_t)n, "%s/apple2gs.nvr", dir);
    return true;
}

void nv_load()
{
    char path[240];
    uint8_t v[256];
    g.nv_done = true;
    if (!nv_path(path, sizeof(path)) || g_api->fs->load(path, v, sizeof(v)) != 256) {
        return;                                            // the first start: the core's own values stay
    }
    for (int i = 0; i < 256; i++) {
        io().wr(A2GS_NV_ADDR, (uint8_t)i);
        io().wr(A2GS_NV_DATA, v[i]);
    }
}

bool nv_save()
{
    char path[240];
    uint8_t v[256];
    for (int i = 0; i < 256; i++) {
        io().wr(A2GS_NV_ADDR, (uint8_t)i);
        g_api->sys->delay_us(2);
        v[i] = io().rd(A2GS_NV_DATA);
    }
    return nv_path(path, sizeof(path)) && g_api->fs->save(path, v, sizeof(v));
}

// ---- floppy drives ---------------------------------------------------------------------------------------------------------------------------------------------
const char *const slot_names[FD_DRIVES] = { "S6D1", "S6D2", "S5D1", "S5D2" };

int do_mount(CoreCtx *c, int d, const char *path, bool ro, OpOut &o)
{
    setup(c);
    if (g_api->ctx->job_cancelled()) {
        fd_cancel();
        return OPE_OK;
    }
    int pct = 0;
    const bool step = g_api->ctx->job_step();
    const int rc = fd_mount(d, path, ro, step, &pct, o.msg, o.msglen);
    if (rc == FD_MORE) {
        g_api->ctx->job_progress(pct, path);
        o.more = true;
        return OPE_OK;
    }
    if (rc == FD_OK) {
        g_api->ctx->mount_notify(slot_names[d]);
    }
    return rc == FD_OK ? OPE_OK : OPE_FAILED;
}

int op_mount(CoreCtx *c, const OpArgs &a, OpOut &o) { return do_mount(c, a.i(1), a.s(0), a.i(2) != 0, o); }

int cold_reset(OpOut &o)
{
    OpResult r;
    memset(&r, 0, sizeof(r));
    const int rc = g_api->ops->call("machine.cold_reset", 0, 0, &r);
    if (rc) {
        snprintf(o.msg, o.msglen, "%s", r.msg);
    }
    return rc;
}

int op_mount_reset(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    const int rc = do_mount(c, a.i(1), a.s(0), false, o);
    if (rc || o.more) {
        return rc;
    }
    g.floppy = 1;                                          // past a hard disk, which the ROM would take first
    return cold_reset(o);
}

int op_eject(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    setup(c);
    if (fd_eject(a.i(0), o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    g_api->ctx->mount_notify(slot_names[a.i(0)]);
    return OPE_OK;
}

// A hard disk image into unit 0 .. 2 (slot 7), through the marked path when it has a header
int op_hd_mount(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    char path[FS_PATH_MAX];
    setup(c);
    if (!gs_hdfs_path(c->fs, a.s(0), path, sizeof(path), o.msg, o.msglen) || sec_mount(c, a.i(1), path, o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    return OPE_OK;
}

int op_hd_boot(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    const int rc = op_hd_mount(c, a, o);
    if (rc) {
        return rc;
    }
    g.floppy = 0;
    return cold_reset(o);
}

// CTRL + Reset on the Apple: the memory stays
int op_warm(CoreCtx *c, const OpArgs &, OpOut &)
{
    setup(c);
    io().wr(A2GS_CTRL, ctrl(A2GS_CTRL_RUN | A2GS_CTRL_WARM));
    io().delay_us(2000);
    io().wr(A2GS_CTRL, ctrl(A2GS_CTRL_RUN));
    return OPE_OK;
}

// "Create ...": an empty image, not formatted (ProDOS, GS/OS and Copy II Plus format it), written in parts
int op_create(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    static CoreFile *f;
    static uint32_t done, size;
    static char full[260];
    static const char *const stem[] = { "blank525", "blank35", "blankhd" }, *const ext[] = { ".dsk", ".po", ".hdv" };
    static const uint32_t bytes[] = { 143360, 819200, 0x7FFF * 512u };      // the largest ProDOS volume short of the last block numbers
    static uint8_t zero[16384];
    setup(c);
    const int k = a.i(1);
    if (g_api->ctx->job_cancelled()) {
        if (f) {
            c->fs->close(f);
            f = 0;
            c->fs->remove(full);
        }
        return OPE_OK;
    }
    if (!f) {
        size = bytes[k];
        if (nf_write_new(c->fs, c->media_dir, a.s(0), stem[k], ext[k], zero, sizeof(zero), full, sizeof(full), o.msg, o.msglen)) {
            return OPE_FAILED;
        }
        f = c->fs->open(full, true);
        done = sizeof(zero);
        if (!f) {
            return say(o, "The new file cannot be opened.");
        }
    }
    const bool step = g_api->ctx->job_step();
    for (int n = 0; done < size && (!step || n < 16); n++) {
        const uint32_t l = size - done < sizeof(zero) ? size - done : (uint32_t)sizeof(zero);
        if (!f->write(done, zero, l)) {
            c->fs->close(f);
            f = 0;
            c->fs->remove(full);
            return say(o, "Writing the new image failed (is the medium full?).");
        }
        done += l;
    }
    g_api->ctx->job_progress((int)((uint64_t)done * 100 / size), full);
    if (done < size) {
        o.more = true;
        return OPE_OK;
    }
    f->sync();
    c->fs->close(f);
    f = 0;
    snprintf(o.msg, o.msglen, "Created %s (not formatted yet)", full);
    return OPE_OK;
}

template <int K> const char *suggest(CoreCtx *c)
{
    static char t[40];
    static const char *const stem[] = { "blank525", "blank35", "blankhd" }, *const ext[] = { ".dsk", ".po", ".hdv" };
    nf_suggest(c->fs, c->media_dir, stem[K], ext[K], t, sizeof(t));
    return t;
}

template <int D> const char *fd_state(CoreCtx *) { return fd_name(D); }

// ---- settings --------------------------------------------------------------------------------------------------------------------------------------------------
// The HDMI picture's 50 / 60 Hz family and the raster the host's A/V port follows (rix-multicore-management notes/large-core-60hz-menu-recipe.md): two writes, no more
int op_set_vsys(CoreCtx *c, const OpArgs &a, OpOut &)
{
    setup(c);
    picture_set_system(c, a.i(0) ? VID_SYS_PAL50 : VID_SYS_NTSC60);
    io().wr(A2GS_VID, a.i(0) ? 0 : 1);
    return OPE_OK;
}

int op_info(CoreCtx *c, const OpArgs &, OpOut &o)
{
    setup(c);
    const uint32_t pc = io().rd(A2GS_PC) | (uint32_t)io().rd(A2GS_PC + 1) << 8 | (uint32_t)io().rd(A2GS_PC + 2) << 16;
    const unsigned lost = io().rd(A2GS_FB_OVER) | (unsigned)io().rd(A2GS_FB_OVER + 1) << 8;
    snprintf(o.msg, o.msglen, "ROM %s, address %02X/%04X, lost picture lines %u", use_rom01() ? "01" : "03", (unsigned)(pc >> 16), (unsigned)(pc & 0xFFFF), lost);
    return OPE_OK;
}

// ---- the service, every 16 ms while the machine runs -----------------------------------------------------------------------------------------------------------
int op_service(CoreCtx *c, const OpArgs &, OpOut &o)
{
    setup(c);
    o.more = engines_poll(c);                              // the sector mailbox, the mouse, the USB keyboard, the pads
    {
        uint8_t ro = 0;
        for (int u = 0; u < SEC_UNITS_MAX; u++) {
            ro |= (uint8_t)(sec_all().unit[u].mounted && !sec_all().unit[u].writable ? 1 << u : 0);
        }
        if (ro != g.hdd_ro) {
            g.hdd_ro = ro;
            io().wr(A2GS_HDD_RO, ro);
            sec_reannounce(c);                             // the bit is read with the mount register
        }
    }
    const uint32_t now = g_api->sys->ms();
    char msg[200];
    msg[0] = 0;
    const uint32_t gone = fd_poll(now, msg, sizeof(msg));
    for (int d = 0; d < FD_DRIVES; d++) {
        if (gone >> d & 1) {
            g_api->ctx->mount_notify(slot_names[d]);
        }
    }
    if (msg[0]) {
        g_api->ctx->notice(msg, false);
        printf("[apple2gs] %s\n", msg);
    }
    if (g.floppy == 2 && now - g.floppy_at >= 30000) {      // the start is over: the next one the machine makes by itself is an ordinary one
        g.floppy = 0;
        io().wr(A2GS_CTRL, ctrl(A2GS_CTRL_RUN));
    }
    const uint8_t s = io().rd(A2GS_NV_SEQ);
    if (s != g.nv_seq) {
        g.nv_seq = s;
        g.nv_wait = true;
        g.nv_at = now;
    } else if (g.nv_wait && now - g.nv_at >= 1500) {
        g.nv_wait = false;
        printf("[apple2gs] battery RAM %s\n", nv_save() ? "saved" : "not saved (no core folder)");
    }
    return OPE_OK;
}

// ---- hooks -----------------------------------------------------------------------------------------------------------------------------------------------------
int hook_init(char *msg, int msglen)
{
    if (g.nv_wait) {                                       // a reset soon after a change in the control panel
        g.nv_wait = false;
        nv_save();
    }
    if (g.floppy == 2) {
        g.floppy = 0;
    }
    fd_flush_all(msg, msglen);
    if (g_c) {
        engines_before_hold(g_c);
    }
    io().wr(A2GS_CTRL, ctrl(A2GS_CTRL_HOLD | A2GS_CTRL_COLD));
    io().mode_reset(true);
    if (g_c) {
        engines_after_hold(g_c);
    }
    return 0;
}

int hook_release(char *msg, int msglen)
{
    if (!g.have03 && !g.have01) {
        snprintf(msg, (size_t)msglen, "No Apple IIgs ROM: put a ROM 03 or ROM 01 into the core's roms folder");
        return 1;
    }
    if (!g.nv_done) {
        nv_load();
        g.nv_seq = io().rd(A2GS_NV_SEQ);
    }
    clock_set();
    io().wr(A2GS_CTRL, ctrl(A2GS_CTRL_HOLD | A2GS_CTRL_RUN | A2GS_CTRL_COLD));
    // The host's reset line first, and time for it to be really gone (on the board the machine was still held when the application had let go of it): then hold and cold end
    // together, in one write, and the ROM sees one power on. Only a reset of the host during the ROM's start could still turn it into a warm one.
    io().mode_reset(false);
    g_api->sys->sleep_ms(300);
    io().wr(A2GS_CTRL, ctrl(A2GS_CTRL_RUN));
    if (g.floppy) {
        g.floppy = 2;
        g.floppy_at = g_api->sys->ms();
    }
    return 0;
}

int hook_flush(char *msg, int msglen) { return fd_flush_all(msg, msglen); }
bool hook_pending() { return fd_pending(); }
void hook_menu_closed() { clock_set(); }

int hook_slot_spec(int slot, char *buf, int n)
{
    bool ro = false;
    const char *p = fd_path(slot, &ro);
    if (!p) {
        return 0;
    }
    const int l = snprintf(buf, (size_t)n, "%s%s", ro ? "ro " : "", p);
    return l < n ? l : -1;
}

int hook_slot_mount(int slot, const char *spec, char *msg, int msglen)
{
    if (g_api->ctx->job_cancelled()) {
        fd_cancel();
        return 0;
    }
    const bool ro = !strncmp(spec, "ro ", 3);
    int pct = 0;
    const int rc = fd_mount(slot, spec + (ro ? 3 : 0), ro, g_api->ctx->job_step(), &pct, msg, msglen);
    if (rc == FD_MORE) {
        g_api->ctx->job_progress(pct, spec);
        return SLOT_MORE;
    }
    return rc;
}

int hook_slot_eject(int slot, char *msg, int msglen) { return fd_eject(slot, msg, msglen); }

const CoreHooks hooks = { sizeof(CoreHooks), hook_init, hook_release, 0, 0, hook_flush, hook_pending, 0, hook_menu_closed, 0, hook_slot_spec, hook_slot_mount, hook_slot_eject, 0, 1, 0 };

const ArgSpec blob_arg[] = { ARG_BLOB("data") };
const ArgSpec bit_arg[] = { ARG_INT("value", 0, 1) };
const ArgSpec mount_args[] = { ARG_PATH("path"), ARG_INT("drive", 0, 3), ARG_INT("ro", 0, 1) };
const ArgSpec boot_args[] = { ARG_PATH("path"), ARG_INT("drive", 0, 3) };
const ArgSpec hd_args[] = { ARG_PATH("path"), ARG_INT("unit", 0, 2) };
const ArgSpec eject_arg[] = { ARG_INT("drive", 0, 3) };
const ArgSpec create_args[] = { ARG_STRING("path", 255), ARG_INT("kind", 0, 2) };

const LibOpDecl ops[] = {
    { "apple2gs.put_rom03", blob_arg, 1, op_put_rom03 }, { "apple2gs.put_rom01", blob_arg, 1, op_put_rom01 }, { "apple2gs.put_adb", blob_arg, 1, op_put_adb },
    { "apple2gs.set_rom", bit_arg, 1, op_set_rom },      { "apple2gs.set_vsys", bit_arg, 1, op_set_vsys },    { "apple2gs.mount", mount_args, 3, op_mount },
    { "apple2gs.mount_reset", boot_args, 2, op_mount_reset }, { "apple2gs.eject", eject_arg, 1, op_eject },   { "apple2gs.hd_mount", hd_args, 2, op_hd_mount },
    { "apple2gs.hd_boot", hd_args, 2, op_hd_boot },      { "apple2gs.warm_reset", 0, 0, op_warm },
    { "apple2gs.create", create_args, 2, op_create },    { "apple2gs.info", 0, 0, op_info },                  { "apple2gs.service", 0, 0, op_service },
};
const LibStateDecl states[] = {
    { "apple2gs.s6d1.image", fd_state<0> }, { "apple2gs.s6d2.image", fd_state<1> }, { "apple2gs.s5d1.image", fd_state<2> }, { "apple2gs.s5d2.image", fd_state<3> },
    { "apple2gs.hd0.image", sec_state<0> }, { "apple2gs.hd1.image", sec_state<1> }, { "apple2gs.hd2.image", sec_state<2> },
    { "apple2gs.suggest.525", suggest<0> }, { "apple2gs.suggest.35", suggest<1> },  { "apple2gs.suggest.hd", suggest<2> },
};
const LibExportDecl exports[] = { { "corehooks", 1, &hooks, (uint32_t)sizeof(CoreHooks) } };

}  // namespace

extern "C" int apple2gs_register(const LibApi *api, LibRecord *out)
{
    if (api->abi_major != U2A_ABI_MAJOR) {
        return 1;
    }
    g_api = api;
    out->ops = ops;
    out->nops = sizeof(ops) / sizeof(ops[0]);
    out->states = states;
    out->nstates = sizeof(states) / sizeof(states[0]);
    out->export_list = exports;
    out->nexport_list = 1;
    return 0;
}
