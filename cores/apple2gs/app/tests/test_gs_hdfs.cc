// The file system in front of the sector engine: raw images pass, a 2MG's header is hidden, refusals, nothing outside the image is written.
#include "gs_hdfs.h"
#include <map>
#include <string>
#include <vector>
static int bad, n; static void ck(bool ok, const char *w) { n++; if (!ok) { bad++; printf("FAIL %s\n", w); } }
typedef std::vector<uint8_t> V;
struct MFile : CoreFile { V *v; bool rw; uint64_t size() { return v->size(); } bool writable() { return rw; } bool read(uint64_t o, void *b, uint32_t l) { if (o + l > v->size()) return false; memcpy(b, &(*v)[o], l); return true; } bool write(uint64_t o, const void *b, uint32_t l) { if (o + l > v->size()) return false; memcpy(&(*v)[o], b, l); return true; } bool sync() { return true; } };
struct MFs : CoreFs { std::map<std::string, V> f; int live = 0; int list(const char *, FsEntry *, int) { return -1; } bool stat(const char *p, uint64_t *s, bool *) { auto i = f.find(p); if (i == f.end()) return false; *s = i->second.size(); return true; } int load(const char *, void *, uint32_t) { return -1; } bool save(const char *, const void *, uint32_t) { return false; } bool remove(const char *) { return false; }
    CoreFile *open(const char *p, bool rw) { auto i = f.find(p); if (i == f.end()) return 0; MFile *m = new MFile; m->v = &i->second; m->rw = rw; live++; return m; } void close(CoreFile *x) { live--; delete x; } };
int main()
{
    MFs in; V m(64 + 512 * 100 + 30, 7); memcpy(&m[0], "2IMGtest", 8); memset(&m[8], 0, 56); m[8] = 64; m[12] = 1; m[24] = 64; uint32_t l = 512 * 100; memcpy(&m[28], &l, 4); in.f["/u/a.2mg"] = m; in.f["/u/a.hdv"] = V(512 * 200, 1); m[19] = 0x80; in.f["/u/ro.2mg"] = m; m[12] = 0; in.f["/u/dos.2mg"] = m; V w(5000); memcpy(&w[0], "WOZ2", 4); in.f["/u/w.woz"] = w;
    CoreFs *fs = gs_hdfs(&in); char p[600], msg[200]; uint8_t b[512];
    ck(gs_hdfs_path(fs, "/u/a.hdv", p, 600, msg, 200) && !strcmp(p, "/u/a.hdv"), "raw path"); CoreFile *f = fs->open(p, true); ck(f && f->size() == 512 * 200, "raw size"); fs->close(f);
    ck(gs_hdfs_path(fs, "/u/a.2mg", p, 600, msg, 200) && strcmp(p, "/u/a.2mg"), "2MG path is marked"); f = fs->open(p, true); ck(f && f->size() == 512 * 100 && f->writable(), "2MG size"); memset(b, 0x5A, 512); ck(f->write(512 * 99, b, 512) && !f->write(512 * 100, b, 512) && !f->read(512 * 100 - 1, b, 2), "limits"); fs->close(f);
    ck(in.f["/u/a.2mg"][64 + 512 * 99] == 0x5A && in.f["/u/a.2mg"][64 + 512 * 100] == 7 && in.f["/u/a.2mg"][0] == '2', "written behind the header only");
    f = fs->open("/u/a.2mg", false); ck(f && f->size() == 64 + 512 * 100 + 30, "a copy sees the whole file"); fs->close(f);
    gs_hdfs_path(fs, "/u/ro.2mg", p, 600, msg, 200); f = fs->open(p, true); ck(f && !f->writable() && !f->write(0, b, 512), "locked 2MG"); fs->close(f);
    ck(!gs_hdfs_path(fs, "/u/dos.2mg", p, 600, msg, 200) && !gs_hdfs_path(fs, "/u/w.woz", p, 600, msg, 200) && !gs_hdfs_path(fs, "/u/no", p, 600, msg, 200), "refusals"); ck(in.live == 0, "all closed");
    printf("%s test_gs_hdfs: %d checks, %d failed\n", bad ? "FAIL" : "PASS", n, bad); return bad != 0;
}
