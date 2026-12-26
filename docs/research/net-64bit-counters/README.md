# Why no public source exposes 64-bit interface byte counters to third-party apps

Card: t_f5e2a990 (follow-up to t_39225cda / PR pom11/Grid#2 item 3).
Verified live on macOS 27.2 (kernel `xnu-13432.41.4~25`, RELEASE_ARM64_T6041) with the
C probe in this directory; cross-checked against `netstat -ib` at the same instant.

Revision note (t_898261b9): the first revision of this document read the message
against a 28-byte `ifm_data` base, which mislabeled every field by one 8-byte slot.
§1's geometry and table and §2's example equations below are rebuilt on the
header-derived base — `sizeof(struct if_msghdr2) = 160`,
`offsetof(struct if_msghdr2, ifm_data) = 32`, `sizeof(struct if_data64) = 128`
(all three printed by the probe itself) — from one measured, same-instant
en0/lo0 run in which the probe's self-check exits 0. The 64-bit masking finding
itself is unchanged.

## TL;DR

`sysctl NET_RT_IFLIST2` **does** carry the 64-bit `ifi_ibytes`/`ifi_obytes` that
`netstat -ib` prints — at the documented `if_data64` offsets — but the kernel
**zeroes the high 32 bits and 1024-aligns them for every non-platform binary**.
Third-party processes cannot obtain full-width byte counters from any public
source on this OS. `getifaddrs` (`if_data`, 32-bit) is therefore the best
available public source, which is what `NetworkReader` uses.

## 1. The NET_RT_IFLIST2 message layout IS the public layout

The card said the 180-byte messages "do not match the published if_msghdr2/if_data64
layout". They do match, field for field, with no base-offset games:
`sizeof(struct if_msghdr2)` is 160 (32-byte prefix: 4-byte msglen/version/type,
`ifm_addrs`, `ifm_flags`, `ifm_index`, then `ifm_snd_len/maxlen/drops` and
`ifm_timer`), `ifm_data` starts at offset 32, `sizeof(struct if_data64)` is 128,
and the message appends the 20-byte link-sockaddr from `rt_msg2`
(`sdl_len = 0x14`, `AF_LINK`): 160 + 20 = 180.

```
msg offset   content                          (public if_msghdr2 + if_var.h if_data64)
0            ifm_msglen(180) ifm_version(5) ifm_type(18 = RTM_IFINFO2)
4            ifm_addrs (0x10 = RTA_DST: one link sockaddr)
8            ifm_flags
12           ifm_index
16..32       ifm_snd_len, ifm_snd_maxlen, ifm_snd_drops, ifm_timer
32           ifm_data (if_data64, 128 bytes) begins — every offset below is
             32 + the public offsetof(if_data64, ifi_*):
  +8   = 40   ifi_mtu          (u32; en0: 1500, lo0: 16384)
  +12  = 44   ifi_metric       (u32)
  +16  = 48   ifi_baudrate     (en0: 4294967295, lo0: 0)
  +24  = 56   ifi_ipackets     (u64 — 64-bit-exact for non-platform, measured)
  +32  = 64   ifi_ierrors
  +40  = 72   ifi_opackets     (u64 — 64-bit-exact, measured)
  +48  = 80   ifi_oerrors
  +56  = 88   ifi_collisions
  +64  = 96   ifi_ibytes       (masked: (low 32) & ~1023 — exact formula, §2)
  +72  = 104  ifi_obytes       (masked likewise, §2)
  +80  = 112  ifi_imcasts      (measured 238515 on en0 — a counter, not a
                                masked byte field; do NOT read 112 as obytes)
  +88  = 120  ifi_omcasts            \
  +96  = 128  ifi_iqdrops             | header-derived (not cross-checked
  +104 = 136  ifi_noproto             | against netstat, which omits them)
  +112 = 144  ifi_recvtiming (u32)    |
  +116 = 148  ifi_xmittiming (u32)   /
  +120 = 152  ifi_lastchange (struct timeval32: u32 tv_sec @152, u32 tv_usec @156)
160          RTA_DST sockaddr_dl trailer (20 bytes, sdl_len = 0x14):
             AF_LINK(18), index, inline interface name (starts ~offset 168)
180          end of message
```

NOTE — the original investigation (t_39225cda) reported `ifi_ipackets` at 56 and
`ifi_opackets` at 72. Those were correct from the start: 56 and 72 ARE the
documented message offsets for the 64-bit `if_data64` fields. The previous
revision of this document "corrected" them to 52/68 against its 28-byte base and
invented a "legacy 4-byte-packed `if_data`" story to explain the mismatch —
that story was an artifact of the wrong base. There is nothing anomalous about
the packet-counter block.

Measured on this kernel, same-instant against the name-filtered `netstat -ib`
link rows, as a non-platform process: the u64 at 56 equals Ipkts **exactly**
(en0: 1435525741, lo0: 361447060) and the u64 at 72 equals Opkts exactly
(en0: 789764551, lo0: 361447060). The packet counters are 64-bit-exact for
non-platform readers; only `ifi_ibytes`/`ifi_obytes` are masked (§2).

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

1. the `(uint32_t)` cast **zeroes bits 32..63**;
2. `P2ALIGN(x, 1024)` rounds the surviving low-32 value **down to a
   multiple of 1024**.

So the expected value at the public offsets is
`mask(x) = (x & 0xFFFFFFFF) & ~1023` (uint64 math), where `x` is the
`netstat -ib` value. Cross-checks, each taken same-instant with a probe run
(self-check exit 0, both arms, en0 and lo0):

```
en0 ibytes (probe u64 @96):
netstat -ib IbQts : 1834588068916   (platform binary: true 64-bit value)
probe @96         : 637033472
1834588068916 & 0xFFFFFFFF = 637033524
P2ALIGN(637033524, 1024)   = 637033472   == probe @96   ✓

en0 obytes (probe u64 @104):
netstat -ib ObQts : 1095712849519
probe @104        : 496188416
1095712849519 & 0xFFFFFFFF = 496189039
P2ALIGN(496189039, 1024)   = 496188416   == probe @104  ✓

lo0 ibytes == obytes (loopback traffic is symmetric; probe u64 @96 and @104):
netstat -ib IbQts/ObQts : 836106699413
probe @96/@104          : 2883043328
836106699413 & 0xFFFFFFFF = 2883043989
P2ALIGN(2883043989, 1024)   = 2883043328  == probe @96 and @104  ✓
```

The en0 pair is asymmetric (masked input ≠ masked output), so the probe's
two-arm self-check cannot pass vacuously.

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
  getifaddrs itself aligns is an open question, §5 — it does not change
  this conclusion.)

## 5. Residual open question (deliberately not chased, budget)

1. t_39225cda's review recorded a getifaddrs value equal to
   `true & 0xFFFFFFFF` **without** the 1024-alignment. If NET_RT_IFLIST2
   applies alignment, getifaddrs (same source struct) plausibly does too —
   the older measurement was not same-tick. Re-verify with a strict probe
   before quoting the getifaddrs path as unaligned.

*Probe: `net_iflist2_probe.c` in this directory (clang, no entitlements). It
derives every printed offset from the SDK headers via `offsetof`, dumps the
labeled fields of one interface, and with `<if_index> <IbQts> <ObQts>` from the
same-instant netstat link row exits 0 iff both byte arms equal `mask(·)`.*
