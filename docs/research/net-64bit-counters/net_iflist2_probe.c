// net_iflist2_probe.c — verify the NET_RT_IFLIST2 if_data64 layout and the
// non-platform byte-counter masking documented in README.md (same directory).
//
//   clang -o net_iflist2_probe net_iflist2_probe.c
//   ./net_iflist2_probe <if_index> [true_ibytes true_obytes]   # values from
//                                                              # netstat -ib
//
// Prints each u64 field of the RTM_IFINFO2 message for <if_index> at its
// documented if_data64 offset. With the two extra args it checks that the
// message's ibytes/obytes equal (true value mod 2^32) rounded down to 1024 —
// the kernel's `x = (uint32_t)P2ALIGN(x, 1024)` for non-platform binaries.
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <net/route.h>
#include <net/if.h>

#define IFI_OFF(field) (28 + (field))  /* if_data64 starts at msg offset 28 */

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s if_index [ibytes obytes]\n", argv[0]); return 2; }
    int want = atoi(argv[1]);
    unsigned long long t_ibytes = argc > 3 ? strtoull(argv[2], NULL, 10) : 0;
    unsigned long long t_obytes = argc > 3 ? strtoull(argv[3], NULL, 10) : 0;

    int mib[6] = { CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0 };
    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) { perror("sysctl size"); return 1; }
    char *buf = malloc(len);
    if (!buf) return 1;
    if (sysctl(mib, 6, buf, &len, NULL, 0) < 0) { perror("sysctl get"); free(buf); return 1; }

    char *p = buf, *end = buf + len;
    while (p + 8 <= end) {
        struct if_msghdr2 *im = (struct if_msghdr2 *)p;
        int msglen = im->ifm_msglen;
        if (msglen <= 0 || p + msglen > end) break;
        if (im->ifm_type == RTM_IFINFO2 && im->ifm_index == want) {
            static const struct { const char *name; int data_off; } f[] = {
                { "ifi_ipackets",  28 }, { "ifi_ierrors",  36 },
                { "ifi_opackets",  44 }, { "ifi_oerrors",  52 },
                { "ifi_collisions", 60 }, { "ifi_imothers", 68 },
                { "ifi_ibytes",   104 - 28 }, { "ifi_obytes", 112 - 28 },
            };
            printf("msglen=%d addrs=0x%x idx=%d\n", msglen, im->ifm_addrs, im->ifm_index);
            unsigned long long ibytes = 0, obytes = 0;
            for (size_t i = 0; i < sizeof f / sizeof f[0]; i++) {
                unsigned long long v = 0;
                memcpy(&v, p + IFI_OFF(f[i].data_off), 8);
                printf("  off %3d %-15s %20llu\n", IFI_OFF(f[i].data_off), f[i].name, v);
                if (!strcmp(f[i].name, "ifi_ibytes")) ibytes = v;
                if (!strcmp(f[i].name, "ifi_obytes")) obytes = v;
            }
            if (argc > 3) {
                unsigned long long exp_i = (t_ibytes & 0xFFFFFFFFULL) & ~1023ULL;
                unsigned long long exp_o = (t_obytes & 0xFFFFFFFFULL) & ~1023ULL;
                printf("expected under mask: ibytes=%llu (%s)  obytes=%llu (%s)\n",
                       exp_i, ibytes == exp_i ? "MATCH" : "MISMATCH",
                       exp_o, obytes == exp_o ? "MATCH" : "MISMATCH");
                free(buf);
                return (ibytes == exp_i && obytes == exp_o) ? 0 : 1;
            }
            free(buf);
            return 0;
        }
        p += msglen;
    }
    fprintf(stderr, "no RTM_IFINFO2 for index %d (errno=%d)\n", want, errno);
    free(buf);
    return 1;
}
