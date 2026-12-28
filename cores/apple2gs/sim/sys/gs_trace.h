// Where a start goes, for the black screen of 2026-12-27: samples of the machine's address bus (registers 0B0-0B2) as the list of the 256 byte pages seen, in the order of their
// first sight, and the addresses seen most since the last clear. For the bench (--trace).
#ifndef GS_TRACE_H
#define GS_TRACE_H
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// The way of the first moments: an entry whenever the machine comes to a page that is not among the last four different ones.
struct GsPath {
    enum { N = 700 };
    uint16_t at[N], page[N];
    uint8_t miss[N];
    uint16_t last[4];
    int n, k;
    void clear() { n = k = 0; memset(last, 0xFF, sizeof(last)); }
    void add(uint32_t ms, uint32_t pc, uint8_t misses)
    {
        const uint16_t p = (uint16_t)(pc >> 8);
        for (int i = 0; i < 4; i++) {
            if (last[i] == p) {
                return;
            }
        }
        last[k] = p;
        k = (k + 1) & 3;
        if (n < N) {
            at[n] = (uint16_t)ms;
            page[n] = p;
            miss[n++] = misses;
        }
    }
    int text(char *o, int n_) const
    {
        int c = snprintf(o, (size_t)n_, "path, ms/bank.page/misses:\n");
        for (int i = 0; i < n && c < n_ - 40; i++) {
            c += snprintf(o + c, (size_t)(n_ - c), "%u/%04X/%02X%s", at[i], page[i], miss[i], i % 10 == 9 ? "\n" : " ");
        }
        c += snprintf(o + c, (size_t)(n_ - c), "\n");
        return c;
    }
};

struct GsTrace {
    enum { PAGES = 400, HOT = 32 };
    uint16_t page[PAGES], at[PAGES];                       // bank and page; ms since the start
    int npages, lost;
    uint32_t hot[HOT], cnt[HOT], samples;
    void clear_hot() { memset(cnt, 0, sizeof(cnt)); samples = 0; }
    void clear() { npages = lost = 0; clear_hot(); }
    void add(uint32_t ms, uint32_t pc)
    {
        const uint16_t p = (uint16_t)(pc >> 8);
        int i = 0;
        while (i < npages && page[i] != p) {
            i++;
        }
        if (i == npages) {
            if (npages < PAGES) {
                page[npages] = p;
                at[npages++] = (uint16_t)(ms > 65535 ? 65535 : ms);
            } else {
                lost++;
            }
        }
        samples++;
        int low = 0;
        for (i = 0; i < HOT; i++) {                        // the rarest one makes room (space saving): what is seen all the time stays
            if (cnt[i] && hot[i] == pc) {
                cnt[i]++;
                return;
            }
            low = cnt[i] < cnt[low] ? i : low;
        }
        hot[low] = pc;
        cnt[low]++;
    }
    int text(char *o, int n) const
    {
        int k = snprintf(o, (size_t)n, "pages, ms/bank.page:\n");
        for (int i = 0; i < npages && k < n - 40; i++) {
            k += snprintf(o + k, (size_t)(n - k), "%u/%04X%s", at[i], page[i], i % 10 == 9 ? "\n" : " ");
        }
        k += snprintf(o + k, (size_t)(n - k), "\nmore pages %d\nhot of %u:", lost, (unsigned)samples);
        for (int i = 0; i < HOT && k < n - 40; i++) {
            if (cnt[i]) {
                k += snprintf(o + k, (size_t)(n - k), " %06X*%u", (unsigned)hot[i], (unsigned)cnt[i]);
            }
        }
        k += snprintf(o + k, (size_t)(n - k), "\n");
        return k;
    }
};
#endif
