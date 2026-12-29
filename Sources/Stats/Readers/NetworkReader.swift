import Foundation
import Darwin
import os.log

@MainActor
class NetworkReader: ObservableObject {
    @Published var uploadSpeed: UInt64 = 0
    @Published var downloadSpeed: UInt64 = 0
    /// False until rates have actually been computed. 0 B/s is a legitimate
    /// reading, so availability needs its own signal; the first tick only
    /// builds the counter baseline and is honestly "no value".
    @Published private(set) var isAvailable = false

    private let logger = Logger(subsystem: "ro.pom.grid", category: "network")
    private var lastByInterface: [String: (inBytes: UInt64, outBytes: UInt64)] = [:]
    private var lastTime: Date?

    /// Only physical `en<digits>` interfaces are counted.
    ///
    /// Virtual interfaces mirror physical traffic and would double-count it:
    /// bridge*/vmenet*/bridge100+ retransmit the same frames as their member
    /// en* ports; ap1 is the AccessPoint peer of an en Wi-Fi port; anpi* are
    /// Apple smart-interface NICs that feed en*. lo0/utun*/awdl0/llw0 are
    /// loopback/tunnel/peer-to-peer plumbing, not uplink traffic.
    nonisolated static func isCounted(name: String) -> Bool {
        guard name.hasPrefix("en") else { return false }
        let digits = name.dropFirst(2)
        guard let first = digits.first, first >= "0", first <= "9" else {
            return false
        }
        return digits.allSatisfy { $0 >= "0" && $0 <= "9" }
    }

    /// Fastest link we credit across a counter wrap: 10 Gbit/s in bytes.
    nonisolated static let maxBytesPerSecond: Double = 1_250_000_000

    /// Bytes moved between two reads of one 32-bit kernel counter.
    ///
    /// The counter starts over every 4 GiB, so a smaller value is usually a
    /// wrap: the wrapping difference is then the real delta. A reset gives
    /// the same picture but an implausibly large difference, so anything
    /// above what a 10 Gbit/s link can move in `elapsed` counts as 0.
    nonisolated static func counterDelta(
        prev: UInt64, cur: UInt64, elapsed: TimeInterval
    ) -> UInt64 {
        if cur >= prev { return cur - prev }
        guard elapsed > 0, elapsed.isFinite else { return 0 }
        let wrapped = UInt32(truncatingIfNeeded: cur) &- UInt32(truncatingIfNeeded: prev)
        return Double(wrapped) <= maxBytesPerSecond * elapsed ? UInt64(wrapped) : 0
    }

    /// Per-interface deltas summed over the interfaces present in both
    /// samples. A new interface establishes a baseline and contributes 0.
    /// Doing this per interface, not on one grand total, keeps the other
    /// interfaces reporting traffic when one counter wraps or resets.
    nonisolated static func perInterfaceDelta(
        prev: [String: (inBytes: UInt64, outBytes: UInt64)],
        cur: [String: (inBytes: UInt64, outBytes: UInt64)],
        elapsed: TimeInterval
    ) -> (inBytes: UInt64, outBytes: UInt64) {
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        for (name, sample) in cur {
            guard let old = prev[name] else { continue }
            totalIn = totalIn.addingReported(
                counterDelta(prev: old.inBytes, cur: sample.inBytes, elapsed: elapsed))
            totalOut = totalOut.addingReported(
                counterDelta(prev: old.outBytes, cur: sample.outBytes, elapsed: elapsed))
        }
        return (inBytes: totalIn, outBytes: totalOut)
    }

    /// Bytes/sec from a byte delta over an elapsed interval. Guards the
    /// first tick (elapsed <= 0), clock anomalies and a post-sleep gap:
    /// the rate is a sane quotient, saturating instead of trapping,
    /// never NaN/Infinity.
    nonisolated static func rates(
        inDelta: UInt64, outDelta: UInt64, elapsed: TimeInterval
    ) -> (download: UInt64, upload: UInt64) {
        guard elapsed > 0, elapsed.isFinite else { return (download: 0, upload: 0) }
        func perSecond(_ delta: UInt64) -> UInt64 {
            let rate = Double(delta) / elapsed
            guard rate.isFinite, rate >= 0 else { return 0 }
            let limit = Double(UInt64.max)  // 1.8446744073709552e19
            if rate >= limit { return UInt64.max }
            return UInt64(rate.rounded(.down))
        }
        return (download: perSecond(inDelta), upload: perSecond(outDelta))
    }

    func read() {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?

        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            logger.error("Failed to get network interfaces")
            // Never freeze on the old rates: no trustworthy read means no value.
            isAvailable = false
            return
        }

        defer { freeifaddrs(ifaddr) }

        var currentSample: [String: (inBytes: UInt64, outBytes: UInt64)] = [:]
        var current = firstAddr

        while true {
            let name = String(cString: current.pointee.ifa_name)

            if NetworkReader.isCounted(name: name), let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let networkData = current.pointee.ifa_data?
                    .assumingMemoryBound(to: if_data.self) {
                // 32-bit kernel counters (ifi_ibytes is UInt32): a busy
                // interface wraps past 4 GiB; counterDelta handles that.
                // (No public 64-bit alternative exists for a third-party
                // app: NET_RT_IFLIST2's if_data64 ibytes/obytes are masked
                // to (low 32 bits, rounded down to 1024) for non-platform
                // binaries — see docs/research/net-64bit-counters/.)
                currentSample[name] = (
                    inBytes: UInt64(networkData.pointee.ifi_ibytes),
                    outBytes: UInt64(networkData.pointee.ifi_obytes))
            }

            if let next = current.pointee.ifa_next {
                current = next
            } else {
                break
            }
        }

        let now = Date()

        if let last = lastTime {
            let elapsed = now.timeIntervalSince(last)
            let delta = NetworkReader.perInterfaceDelta(
                prev: lastByInterface, cur: currentSample, elapsed: elapsed)
            let r = NetworkReader.rates(
                inDelta: delta.inBytes, outDelta: delta.outBytes,
                elapsed: elapsed)
            downloadSpeed = r.download
            uploadSpeed = r.upload
            isAvailable = true
        }

        lastByInterface = currentSample
        lastTime = now
    }
}

private extension UInt64 {
    /// Saturating add — a tick can never overflow into a crash.
    func addingReported(_ other: UInt64) -> UInt64 {
        let (sum, overflow) = addingReportingOverflow(other)
        return overflow ? UInt64.max : sum
    }
}
