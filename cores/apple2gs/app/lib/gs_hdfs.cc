// See gs_hdfs.h.
#include "gs_hdfs.h"
#include <string.h>

namespace {

struct Part { uint32_t off, len; bool ro; };

uint32_t le32(const uint8_t *p) { return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

// 1: a header, `p` filled; 0: a raw image; -1: damaged or not for a hard disk
int header(CoreFile *f, Part *p)
{
    uint8_t h[128];
    const uint64_t size = f->size();
    if (size < 1024 || !f->read(0, h, sizeof(h))) {
        return -1;
    }
    if (!memcmp(h, "WOZ1", 4) || !memcmp(h, "WOZ2", 4)) {
        return -1;
    }
    if (!memcmp(h, "2IMG", 4)) {
        const uint32_t off = le32(h + 24), len = le32(h + 28), blocks = le32(h + 20);
        const uint64_t room = off < size ? size - off : 0;
        if (off < 52 || room < 512 || le32(h + 12) != 1) {
            return -1;                                      // DOS order and nibbles are floppy disks
        }
        const uint64_t want = len ? len : (uint64_t)blocks * 512;
        *p = { off, (uint32_t)((want && want <= room ? want : room) & ~511ull), (h[19] & 0x80) != 0 };
        return 1;
    }
    return 0;
}

class PartFile : public CoreFile {
public:
    PartFile(CoreFile *f, const Part &p) : f_(f), p_(p) { }
    uint64_t size() override { return p_.len; }
    bool writable() override { return !p_.ro && f_->writable(); }
    bool read(uint64_t o, void *b, uint32_t l) override { return o + l <= p_.len && f_->read(p_.off + o, b, l); }
    bool write(uint64_t o, const void *b, uint32_t l) override { return writable() && o + l <= p_.len && f_->write(p_.off + o, b, l); }
    bool sync() override { return f_->sync(); }
    CoreFile *f_;
    Part p_;
};

class HdFs : public CoreFs {
public:
    explicit HdFs(CoreFs *i) : i_(i) { for (PartFile *&p : open_) { p = 0; } }
    int list(const char *d, FsEntry *o, int m) override { return i_->list(d, o, m); }
    bool loading() const override { return i_->loading(); }
    const char *why() const override { return i_->why(); }
    bool file_loading(bool t) override { return i_->file_loading(t); }
    const char *open_note() const override { return i_->open_note(); }
    int list_short(const char *d, FsEntryShort *o, int m) override { return i_->list_short(d, o, m); }
    int load(const char *p, void *b, uint32_t m) override { return i_->load(p, b, m); }
    bool save(const char *p, const void *b, uint32_t l) override { return i_->save(p, b, l); }
    bool remove(const char *p) override { return i_->remove(p); }
    bool free_bytes(const char *p, uint64_t *o) override { return i_->free_bytes(p, o); }
    bool medium_info(const char *n, MediumInfo *o) override { return i_->medium_info(n, o); }
    bool writable(const char *p) override { return i_->writable(p); }
    bool mkdir(const char *p) override { return i_->mkdir(p); }
    bool rename(const char *a, const char *b) override { return i_->rename(a, b); }
    bool stat(const char *p, uint64_t *s, bool *d) override
    {
        char real[FS_PATH_MAX];
        return i_->stat(marked(p, real) ? real : p, s, d);
    }
    CoreFile *open(const char *path, bool rw) override
    {
        char real[FS_PATH_MAX];
        if (!marked(path, real)) {
            return i_->open(path, rw);
        }
        CoreFile *f = i_->open(real, rw);
        Part p;
        if (f && header(f, &p) == 1) {
            for (PartFile *&slot : open_) {
                if (!slot) {
                    slot = new PartFile(f, p);
                    if (slot) {
                        return slot;
                    }
                    break;
                }
            }
        }
        if (f) {
            i_->close(f);
        }
        return 0;
    }
    void close(CoreFile *f) override
    {
        for (PartFile *&slot : open_) {
            if (slot && slot == f) {
                i_->close(slot->f_);
                delete slot;
                slot = 0;
                return;
            }
        }
        i_->close(f);
    }

private:
    static bool marked(const char *p, char *real)
    {
        const size_t l = strlen(p), m = sizeof(GS_HDFS_MARK) - 1;
        if (l <= m || l - m >= FS_PATH_MAX || strcmp(p + l - m, GS_HDFS_MARK)) {
            return false;
        }
        memcpy(real, p, l - m);
        real[l - m] = 0;
        return true;
    }
    CoreFs *i_;
    PartFile *open_[8];
};

}  // namespace

CoreFs *gs_hdfs(CoreFs *inner)
{
    static CoreFs *one;
    if (!one) {
        one = new HdFs(inner);
    }
    return one ? one : inner;
}

bool gs_hdfs_path(CoreFs *fs, const char *path, char *out, int n, char *msg, int msglen)
{
    const char *s = strrchr(path, '/');
    char shown[64];
    fs_short_name(shown, sizeof(shown), s ? s + 1 : path);
    CoreFile *f = fs->open(path, false);
    if (!f) {
        snprintf(msg, (size_t)msglen, "%s: cannot open the file", shown);
        return false;
    }
    Part p;
    const int h = header(f, &p);
    fs->close(f);
    if (h < 0) {
        snprintf(msg, (size_t)msglen, "%s: this is no hard disk image (raw blocks or a ProDOS ordered .2mg)", shown);
        return false;
    }
    if (snprintf(out, (size_t)n, "%s%s", path, h ? GS_HDFS_MARK : "") >= n) {
        snprintf(msg, (size_t)msglen, "%s: the path is too long", shown);
        return false;
    }
    return true;
}
