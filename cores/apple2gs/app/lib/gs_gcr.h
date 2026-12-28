// The floppy formats of the Apple IIgs core as bit streams (no file, no core access: the bench and the unit tests use it as it is).
// A track is a run of bits, first bit = bit 7 of byte 0, as the WOZ format stores it and as rtl/trx/gs_trk.v plays it.
#ifndef GS_GCR_H
#define GS_GCR_H
#include <stdint.h>

#define GS_TRACK_BYTES 16384u                 // the room of one track in the DDR2
#define GS_BITS_525    51024u                 // about 200 ms of 4 us cells as the gateware spins the disk
#define GS_SECT_35(cyl) (12 - (cyl) / 16)

// 5.25", 16 sectors of 256 bytes. `sec` holds the sectors by PHYSICAL number. Returns the number of bits.
uint32_t gs_enc_525(uint8_t *track, const uint8_t *sec, int vol, int trk);
// What a track holds: bit n of the result = physical sector n was found with right checksums, its data at sec + n * 256.
uint32_t gs_dec_525(const uint8_t *track, uint32_t bits, uint8_t *sec, int trk);
// Position of physical sector p in a file of DOS order (.dsk, .do) or ProDOS order (.po)
int gs_skew_dos(int p);
int gs_skew_prodos(int p);

// 3.5", 512 byte blocks by sector number, GS_SECT_35(cyl) of them
uint32_t gs_enc_35(uint8_t *track, const uint8_t *blk, int cyl, int side, int sides);
uint32_t gs_dec_35(const uint8_t *track, uint32_t bits, uint8_t *blk, int cyl, int side);
// First block of a cylinder's side in an 800 KB image (sides = 2) or a 400 KB one (1)
uint32_t gs_block_35(int cyl, int side, int sides);

// A track of a .nib file (6656 bytes as a Disk II card reads them): runs of FF become ten bit sync bytes again
uint32_t gs_enc_nib(uint8_t *track, const uint8_t *nib, uint32_t n);
#endif
