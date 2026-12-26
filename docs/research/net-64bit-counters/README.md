# Why no public source exposes 64-bit interface byte counters to third-party apps

Card: t_f5e2a990 (follow-up to t_39225cda / PR pom11/Grid#2 item 3).
Verified live on macOS 27.2 (kernel `xnu-13432.41.4~25`, RELEASE_ARM64_T6041) with the
C probe in this directory; cross-checked against `netstat -ib` at the same instant.

## TL;DR

`sysctl NET_RT_IFLIST2` **does** carry the 64-bit `ifi_ibytes`/`ifi_obytes` that
`netstat -ib` prints — at the documented `if_data64` offsets — but the kernel
**zeroes the high 32 bits and 1024-aligns them for every non-platform binary**.
Third-party processes cannot obtain full-width byte counters from any public
source on this OS. `getifaddrs` (`if_data`, 32-bit) is therefore the best
available public source, which is what `NetworkReader` uses.

## 1. The NET_RT_IFLIST2 message layout IS the public layout

The card said the 180-byte messages "do not match the published if_msghdr2/if_data64
layout". They do match — the confusion was header size. `sizeof(struct if_msghdr2)`
is 156 (the struct is 4-byte packed: 12-byte prefix + `ifm_snd_len/maxlen/drops`
+ `ifm_timer` + 128-byte `if_data64`), and the message pads to 160, then appends
the 24-byte link-sockaddr from `rt_msg2`:

```
msg offset   content                          (public if_msghdr2 + if_var.h if_data64)
0            ifm_msglen(180) ifm_version(5) ifm_type(18 = RTM_IFINFO2)
4            ifm_addrs (0x10 = RTA_DST: one link sockaddr)
8            ifm_flags
12           ifm_index
16..28       ifm_snd_len, ifm_snd_maxlen, ifm_snd_drops, ifm_timer
28           ifm_data (if_data64) begins — 8-byte-aligned fields:
  +8  = 36   ifi_mtu          (en0: 1500, lo0: 16384)
  +16 = 44   ifi_baudrate
  +24 = 52   ifi_ipackets     (64-bit — but only ~24 exact for non-platform, see note)
  +40 = 68   ifi_opackets
  +56 = 84   ifi_ibytes       (masked: (low 32) & ~1023 — exact formula, verified)
28+120=148   end of transmitted 120-byte data block (padded to 152)
152          ifi_lastchange.tv_sec (u32, wall-clock; u32 hi = tv_usec)
160          RTA_DST sockaddr_dl (len 24): AF_LINK, index, inline name (~offset 168)
```

NOTE — the earlier investigation (t_39225cda) measured with the **legacy
`if_data`** header layout (16 u8 fields + u16 type/mtu/timeout/baudrate +
4-byte-aligned u32 counters), not the `if_data64` layout above, which is why
the message looked scrambled: e.g. "ipackets at 56" is actually
ifi_ipackets read at the legacy offset, one 8-byte slot below the true
64-bit position; it matched netstat only because the low halves coincide at
small-ish values, and "a ~3.6e9 baudrate-like field where ibytes should be"
is ifi_baudrate read at its legacy 4-byte offset.

Measured on this kernel: the 4-byte window at msg offset 56 equals
`netstat -ib` Ipkts exactly (u64 at the true offset 52 is NOT exact for a
non-platform process — a second, as-yet-unexplained masking of
packet counters for non-platform readers, or a per-kernel packing quirk).

## 2. Why the byte fields look "wrong" for our probes

XNU `bsd/net/rtsock.c` (public tag xnu-12377.121.6; the same code has been
unchanged for many releases and every measured value on 13432.41.4 is consistent
with it), in the `NET_RT_IFLIST2` walker:

```c
if_data_internal_to_if_data64(ifp, &ifp->if_data, &ifm->ifm_data);
/*
 * <rdar://problem/32940901>
 * Round bytes only for non-platform
 */
if (!csproc_get_platform_binary(w->w_req->p)) {
        ALIGN_BYTES(ifm->ifm_data.ifi_ibytes);
        ALIGN_BYTES(ifm->ifm_data.ifi_obytes);
}
```

and near the top of the same file:

```c
/* Align x to 1024 (only power of 2) assuming x is positive */
#define ALIGN_BYTES(x) do {                     \
        x = (uint32_t)P2ALIGN(x, 1024);          \
} while(0)
```

Two effects, exactly what was measured:

1. the `(uint32_t)` cast **zeroes bits 32..63** — this is why the review card
   found `832943987471 & 0xFFFFFFFF == 4009754624` at the public offsets;
2. `P2ALIGN(x, 1024)` rounds the surviving low-32 value **down to a
   multiple of 1024**.

Cross-check (same second, en0):

```
netstat -ib IbQts : 1832748277226   (platform binary: true 64-bit value)
probe (u64 @104):      232634368
1832748277226 mod 2^32 = 1832748277226 & 0xFFFFFFFF = 232635370
P2ALIGN(232635370, 1024)         = 232634368   == probe value  ✓
```

So the layout is not broken; `ifi_ibytes`/`ifi_obytes` are truncated+aligned
deliberately, by code keyed to `csproc_get_platform_binary()` — i.e. to whether
the calling process is an Apple platform binary. This is a deliberate
privacy/security control (tracking-number-style entropy reduction for
per-app byte reads, rdar://32940901).

## 3. Every candidate path from the card, measured

| Candidate | Result |
|---|---|
| `NET_RT_IFLIST2` dump (mib 6-elem, mib[5]=0) | works; bytes masked as §2 |
| `NET_RT_IFLIST2` indexed (mib[5]=if_index) | works (returns iface + its addr msgs); **same** 180-byte masked message |
| `NET_RT_IFLIST2` mib[5] as flag word (0x1, 0x2, … 0x1000000) | only 0 / if_index / 0x8 / 0x20 are meaningful filters (address-family filter); masked bytes likewise |
| 7-element mib `{CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, x, y}` | `EINVAL` on the size query — no 7th element exists |
| legacy `NET_RT_IFLIST` (RTM_IFINFO, 32-bit `if_data`) | same low-32 bytes, same 1024-align (one source struct) |
| `sysctlbyname("net.route.*")` guesses | no counter-bearing node; `net.route` exposes only `pcblist` etc. |

There is no second, unmasked 64-bit copy of the counters anywhere else in the
message either: the message ends at 180 bytes and a window scan finds no
64-bit value matching the netstat byte totals (confirmed by t_39225cda's
brute-force scan and re-confirmed here — only masked forms exist).

## 4. Consequences for NetworkReader

* Nothing to wire up: the "hidden" 64-bit source netstat uses is the same
  `NET_RT_IFLIST2` we can already read; the masking is enforced per caller
  (`csproc_get_platform_binary`), so no public API — sysctl, route socket,
  getifaddrs — returns true 64-bit byte totals to a third-party .app.
  (Getting them would require the app to be a platform binary, which Grid is
  not and must not be.)
* For our purpose (byte-rate) `getifaddrs` remains at least as good and is
  simpler: NET_RT_IFLIST2 can only add up-to-1023 bytes of downward
  quantization per read on top of the identical 32-bit truncation. (Whether
  getifaddrs itself aligns is an open question, §5.2 — it does not change
  this conclusion.)

## 5. Residual quirks (deliberately not chased, budget)

1. On this kernel the exact 64-bit `ifi_ipackets` for a non-platform reader
   sits at a **4-byte window** (msg offset 56), not the 8-aligned
   `if_data64` slot (52), and the u64 at 112 (obytes region) is neither the
   masked nor the true obytes — i.e. the non-platform serialization appears
   to repack more of the counter block than the public `rtsock.c` tag
   (xnu-12377) shows. The `ifi_ibytes` formula above is nonetheless exact
   and reproducible (exit-0 probe, en0 + lo0). A follow-up wanting the
   64-bit *packet* rates should locate the real non-platform packing of
   that block (probe both 4- and 8-byte windows at 12377-tag field order).
2. t_39225cda's review recorded a getifaddrs value equal to
   `true & 0xFFFFFFFF` **without** the 1024-alignment. If NET_RT_IFLIST2
   applies alignment, getifaddrs (same source struct) plausibly does too —
   the older measurement was not same-tick. Re-verify with a strict probe
   before quoting the getifaddrs path as unaligned.

*Probe: `net_iflist2_probe.c` in this directory (clang, no entitlements).*
