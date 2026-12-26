import Foundation
import os.log

@MainActor
class DiskReader: ObservableObject {
    struct Usage: Equatable {
        let free: UInt64
        let used: UInt64
        let total: UInt64
    }

    @Published var free: UInt64 = 0
    @Published var used: UInt64 = 0
    @Published var total: UInt64 = 0

    private let logger = Logger(subsystem: "ro.pom.grid", category: "disk")

    /// Derive free/used/total from raw volume values.
    ///
    /// Prefers the important-usage free capacity (what Finder shows); falls
    /// back to the plain available capacity when it is nil or 0. Free is
    /// clamped to total so used can never underflow. Returns nil when no
    /// usable total is present, so the caller keeps its last good reading.
    nonisolated static func deriveUsage(total: Int64?, importantFree: Int64?, plainFree: Int64?) -> Usage? {
        guard let total, total > 0 else { return nil }
        var free = importantFree ?? 0
        if free <= 0 { free = plainFree ?? 0 }
        if free < 0 { free = 0 }
        let totalValue = UInt64(total)
        let freeValue = min(UInt64(free), totalValue)
        return Usage(free: freeValue, used: totalValue - freeValue, total: totalValue)
    }

    func read() {
        let url = URL(fileURLWithPath: "/")

        do {
            let values = try url.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ])

            // total and plain available are Int?; important-usage is Int64?
            let totalRaw = values.volumeTotalCapacity.map { Int64($0) }
            let plainRaw = values.volumeAvailableCapacity.map { Int64($0) }
            if let usage = Self.deriveUsage(total: totalRaw,
                                            importantFree: values.volumeAvailableCapacityForImportantUsage,
                                            plainFree: plainRaw) {
                total = usage.total
                free = usage.free
                used = usage.used
            }
        } catch {
            // Keep the last good reading; just log.
            logger.error("Failed to get disk info: \(error.localizedDescription)")
        }
    }
}
