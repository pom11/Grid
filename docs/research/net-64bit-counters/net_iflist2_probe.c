// net_iflist2_probe.c — verify the NET_RT_IFLIST2 if_data64 layout and the
// non-platform byte-counter masking documented in README.md (same directory).
//
//   clang -o net_iflist2_probe net_iflist2_probe.c
//   ./net_iflist2_probe <if_index>                     # dump
//   ./net_iflist2_probe <if_index> <ibytes> <obytes>   # dump + self-check,
//                                                      # values from netstat -ib
//
// Field offsets are computed as offsetof(if_msghdr2, ifm_data) +
// offsetof(if_data64, ifi_*) from the public SDK headers, so the labels can
// never drift from the shipped layout again.
//
// With exactly two extra args it checks that the message's ibytes/obytes
// equal (netstat value & 0xFFFFFFFF) rounded down to a multiple of 1024 —
// the kernel's `x = (uint32_t)P2ALIGN(x, 1024)` for non-platform binaries.
// Exit 0 only if BOTH byte arms match (pass both the IbQts and ObQts from
// the same-instant, name-filtered `netstat -ib` link row).
#include <errno.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <net/route.h>
#include <net/if.h>
#include <net/if_dl.h>

/* ifi_* field -> RTM_IFINFO2 message offset, straight from the headers. */
#define IFI_OFF(member) \
    ((int)(offsetof(struct if_msghdr2, ifm_data) + offsetof(struct if_data64, member)))

/* Netstat-style mask: low 32 bits, rounded down to 1024 (uint64 math). */
static unsigned long long mask32_1024(unsigned long long x) {
    return (x & 0xFFFFFFFFULL) & ~1023ULL;
}

int main(int argc, char **argv) {
    if (argc != 2 && argc != 4) {
        fprintf(stderr, "usage: %s if_index [ibytes obytes]\n", argv[0]);
        return 2;
    }
    int want = atoi(argv[1]);
    int check = (argc == 4);
    unsigned long long t_ibytes = check ? strtoull(argv[2], NULL, 10) : 0;
    unsigned long long t_obytes = check ? strtoull(argv[3], NULL, 10) : 0;

    printf("header geometry: sizeof(if_msghdr2)=%zu ifm_data@%zu sizeof(if_data64)=%zu\n",
           sizeof(struct if_msghdr2), offsetof(struct if_msghdr2, ifm_data),
           sizeof(struct if_data64));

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
            static const struct { const char *name; int off; } f[] = {
                { "ifi_baudrate",   IFI_OFF(ifi_baudrate)   },
                { "ifi_ipackets",   IFI_OFF(ifi_ipackets)   },
                { "ifi_ierrors",    IFI_OFF(ifi_ierrors)    },
                { "ifi_opackets",   IFI_OFF(ifi_opackets)   },
                { "ifi_oerrors",    IFI_OFF(ifi_oerrors)    },
                { "ifi_collisions", IFI_OFF(ifi_collisions) },
                { "ifi_ibytes",     IFI_OFF(ifi_ibytes)     },
                { "ifi_obytes",     IFI_OFF(ifi_obytes)     },
                { "ifi_imcasts",    IFI_OFF(ifi_imcasts)    },
            };
            /* link-sockaddr trailer right after the 160-byte header */
            const struct sockaddr_dl *s =
                (const struct sockaddr_dl *)(p + sizeof(struct if_msghdr2));
            char name[32] = "?";
            if (msglen >= (int)(sizeof(struct if_msghdr2) + 1) && s->sdl_nlen > 0) {
                size_t n = s->sdl_nlen < sizeof name - 1 ? s->sdl_nlen : sizeof name - 1;
                memcpy(name, s->sdl_data, n);
                name[n] = '\0';
            }
            printf("msglen=%d addrs=0x%x idx=%d name=%s  trailer: len=0x%x fam=%d nlen=%u\n",
                   msglen, im->ifm_addrs, im->ifm_index, name,
                   s->sdl_len, s->sdl_family, s->sdl_nlen);
            unsigned int mtu32 = 0;
            memcpy(&mtu32, p + IFI_OFF(ifi_mtu), 4);
            printf("  off %3d %-15s %20u  (u32)\n", IFI_OFF(ifi_mtu), "ifi_mtu", mtu32);
            unsigned long long ibytes = 0, obytes = 0;
            for (size_t i = 0; i < sizeof f / sizeof f[0]; i++) {
                unsigned long long v = 0;
                memcpy(&v, p + f[i].off, 8);
                printf("  off %3d %-15s %20llu\n", f[i].off, f[i].name, v);
                if (!strcmp(f[i].name, "ifi_ibytes")) ibytes = v;
                if (!strcmp(f[i].name, "ifi_obytes")) obytes = v;
            }
            free(buf);
            if (!check) return 0;
            unsigned long long exp_i = mask32_1024(t_ibytes);
            unsigned long long exp_o = mask32_1024(t_obytes);
            printf("self-check (mask(x) = (x & 0xFFFFFFFF) & ~1023):\n"
                   "  ibytes @%d: %llu vs mask(%s)=%llu  %s\n"
                   "  obytes @%d: %llu vs mask(%s)=%llu  %s\n",
                   IFI_OFF(ifi_ibytes), ibytes, argv[2], exp_i,
                   ibytes == exp_i ? "MATCH" : "MISMATCH",
                   IFI_OFF(ifi_obytes), obytes, argv[3], exp_o,
                   obytes == exp_o ? "MATCH" : "MISMATCH");
            return (ibytes == exp_i && obytes == exp_o) ? 0 : 1;
        }
        p += msglen;
    }
    fprintf(stderr, "no RTM_IFINFO2 for index %d (errno=%d)\n", want, errno);
    free(buf);
    return 1;
}
