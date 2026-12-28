// Hard disk images with a header in front (.2mg, DiskCopy 4.2) for the base's sector engine, which knows raw images only: a file system in front of the application's own. The path of such an
// image carries a mark no real file has, so everything else (the file manager's copies above all) sees the files as they are, and a stored mount works after a restart.
#ifndef GS_HDFS_H
#define GS_HDFS_H
#include "fsif.h"
#define GS_HDFS_MARK " [2mg]"
CoreFs *gs_hdfs(CoreFs *inner);                             // made once
// The path to hand to the sector engine for `path`: itself for a raw image, marked when the file has a header. False and a sentence when it is no disk image (or a .woz).
bool gs_hdfs_path(CoreFs *fs, const char *path, char *out, int n, char *msg, int msglen);
#endif
