import Foundation
import Darwin.Mach
import os.log

@MainActor
class CPUReader: ObservableObject {
    @Published var usage: Double = -1 // 0.0 to 1.0, -1 = no trustworthy value yet
    var isAvailable: Bool { usage >= 0 }

    private let logger = Logger(subsystem: "ro.pom.grid", category: "cpu")
    private let hostPort = mach_host_self()
    // Per-core [user, system, idle, nice] ticks, raw UInt32.
    private var lastTicks: [[UInt32]]?

    /// Tick deltas computed per core with wrapping UInt32 arithmetic.
    ///
    /// The kernel's per-state tick counters are 32-bit; summing them into
    /// UInt64 first (as before) made a wrapped core counter subtract to a
    /// negative number and trap the whole app on `UInt64 - UInt64`.
    /// Wrapping subtraction per core gives the correct delta across a
    /// wraparound and can never overflow.
    /// Returns nil when no delta can be trusted: no baseline, a changed
    /// core count (hot-plug/SMT transitions — re-baseline instead),
    /// mismatched row shapes, or a zero total.
    nonisolated static func usage(
        current: [[UInt32]], previous: [[UInt32]]
    ) -> Double? {
        guard !current.isEmpty,
              current.count == previous.count else { return nil }
        var total: UInt64 = 0
        var active: UInt64 = 0
        for (curRow, prevRow) in zip(current, previous) {
            guard curRow.count >= 4, prevRow.count >= 4 else { return nil }
            let user = UInt64(curRow[0] &- prevRow[0])
            let system = UInt64(curRow[1] &- prevRow[1])
            let idle = UInt64(curRow[2] &- prevRow[2])
            let nice = UInt64(curRow[3] &- prevRow[3])
            total = total &+ user &+ system &+ idle &+ nice
            active = active &+ user &+ system &+ nice
        }
        guard total > 0 else { return nil }
        return Double(active) / Double(total)
    }

    func read() {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        var numCPUsU: UInt32 = 0

        let result = host_processor_info(
            hostPort,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUsU,
            &cpuInfo,
            &numCPUInfo
        )

        guard result == KERN_SUCCESS, let cpuInfo = cpuInfo else {
            logger.error("Failed to get CPU info: \(result)")
            // Never freeze on the old value: no trustworthy read means no value.
            usage = -1
            return
        }

        numCPUs = natural_t(numCPUsU)

        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: cpuInfo),
                vm_size_t(Int(numCPUInfo) * MemoryLayout<integer_t>.stride)
            )
        }

        var ticks: [[UInt32]] = []
        ticks.reserveCapacity(Int(numCPUs))
        for i in 0..<Int(numCPUs) {
            let offset = Int(CPU_STATE_MAX) * i
            ticks.append([
                UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_USER)]),
                UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_SYSTEM)]),
                UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_IDLE)]),
                UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_NICE)]),
            ])
        }

        if let last = lastTicks, let value = CPUReader.usage(
            current: ticks, previous: last) {
            usage = value
        } else {
            // No baseline yet, or the delta cannot be trusted (core-count
            // change, bad row shapes, zero total): show "no value", not
            // the previous tick's number.
            usage = -1
        }

        lastTicks = ticks
    }
}
