// The four floppy drives of the Apple IIgs core (0, 1 = 5.25", 2, 3 = 3.5"): takes disk images apart into bit streams for the gateware (rtl/trx/gs_trk.v) and brings what the machine wrote back into
// the files. Images: .woz (1 and 2, bit for bit), .dsk .do (DOS order), .po (ProDOS order), .nib, .2mg, DiskCopy 4.2 (read only), raw 400 KB / 800 KB. Pure: SvcIo and CoreFs.
#ifndef GS_FLOPPY_H
#define GS_FLOPPY_H
#include <stdint.h>
#include "fsif.h"
#include "svc_io.h"

enum { FD_OK = 0, FD_FAIL = 1, FD_MORE = 2 };
#define FD_DRIVES 4

void fd_setup(const SvcIo *io, CoreFs *fs);
// Mounts `path`; the old disk is written back and taken out first. step: one part of the work a call (FD_MORE: call again with the same arguments, pct says how far it is).
int fd_mount(int d, const char *path, bool ro, bool step, int *pct, char *msg, int msglen);
void fd_cancel();                                          // drops a mount that is half done: the drive is empty then
// Writes back, then takes the disk out; a write-back that fails leaves it in.
int fd_eject(int d, char *msg, int msglen);
int fd_flush_all(char *msg, int msglen);
bool fd_pending();
const char *fd_name(int d);                                // null: empty
const char *fd_path(int d, bool *ro);                      // null: empty
// Called while the machine runs, every few milliseconds. Returns the drives (bits) the machine itself has emptied (the 3.5" drives' eject); a sentence for the screen in msg when there is one.
uint32_t fd_poll(uint32_t now_ms, char *msg, int msglen);
#endif
