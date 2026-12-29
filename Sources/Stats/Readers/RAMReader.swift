import Foundation
import Darwin.Mach
import os.log

@MainActor
class RAMReader: ObservableObject {
    @Published var free: UInt64 = 0
    @Published var used: UInt64 = 0
    /// False until the first fully-successful read. 0 bytes free/used are
    /// legitimate values, so availability needs its own signal.
    @Published private(set) var isAvailable = false

    let total: UInt64

    private let logger = Logger(subsystem: "ro.pom.grid", category: "ram")
    private let hostPort = mach_host_self()

    init() {
        total = ProcessInfo.processInfo.physicalMemory
    }

    /// Memory Used as Activity Monitor reports it:
    /// (internal pages − purgeable) + wired + compressed.
    ///
    /// `active_count` is NOT usable here: it already contains file-cache and
    /// purgeable pages, so adding active + wired + compressor + purgeable
    /// double-counts and overstates "used". Internal page count minus
    /// purgeable is the kernel's own anonymous-internal tally.
    /// The result is clamped at 0 below and at total bytes above.
    nonisolated static func usedBytes(
        internalPages: UInt64,
        purgeablePages: UInt64,
        wirePages: UInt64,
        compressorPages: UInt64,
        pageSize: UInt64,
        totalBytes: UInt64
    ) -> UInt64 {
        guard pageSize > 0, totalBytes > 0 else { return 0 }
        let internalActive = internalPages > purgeablePages
            ? internalPages - purgeablePages : 0
        // Saturate the page sum so absurd kernel counts cannot overflow,
        // then cap at the page count that fits in totalBytes.
        let maxPages = totalBytes / pageSize
        var pages = internalActive
        for add in [wirePages, compressorPages] {
            let (sum, overflow) = pages.addingReportingOverflow(add)
            pages = (overflow || sum > maxPages) ? maxPages + 1 : sum
            if pages > maxPages { return totalBytes }
        }
        return pages * pageSize
    }

    func read() {
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        var stats = vm_statistics64_data_t()

        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(
                    hostPort,
                    HOST_VM_INFO64,
                    $0,
                    &size
                )
            }
        }

        guard result == KERN_SUCCESS else {
            logger.error("Failed to get RAM info: \(result)")
            // Never freeze on the old value: no trustworthy read means no value.
            isAvailable = false
            return
        }

        let pageSize = UInt64(vm_kernel_page_size)
        let freePages = UInt64(stats.free_count)

        free = freePages * pageSize
        used = RAMReader.usedBytes(
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            wirePages: UInt64(stats.wire_count),
            compressorPages: UInt64(stats.compressor_page_count),
            pageSize: pageSize,
            totalBytes: total)
        isAvailable = true
    }
}
