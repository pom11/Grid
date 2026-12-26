import Foundation
import Combine
import IOKit
import os.log

private let log = Logger(subsystem: "ro.pom.grid", category: "gpu")

final class GPUReader: ObservableObject {
    @Published var usage: Double = -1 // 0.0 to 1.0, -1 = unavailable
    var isAvailable: Bool { usage >= 0 }

    /// Maps a raw "Device Utilization %" reading to the published range.
    /// nil (no reading this tick) means unavailable: -1, so a read that
    /// fails after earlier reads succeeded never freezes on the old value.
    nonisolated static func usageValue(utilization: Int?) -> Double {
        guard let util = utilization else { return -1 }
        return min(max(Double(util), 0), 100.0) / 100.0
    }

    func read() {
        var found: Int?

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        )
        if result != KERN_SUCCESS {
            log.debug("IOServiceGetMatchingServices failed: \(result)")
        } else {
            defer { IOObjectRelease(iterator) }

            var entry: io_object_t = IOIteratorNext(iterator)
            while entry != 0 {
                defer {
                    IOObjectRelease(entry)
                    entry = IOIteratorNext(iterator)
                }

                var properties: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = properties?.takeRetainedValue() as? [String: Any],
                      let stats = dict["PerformanceStatistics"] as? [String: Any] else {
                    continue
                }

                if let util = stats["Device Utilization %"] as? Int
                    ?? stats["GPU Activity(%)"] as? Int {
                    found = util
                    break
                }
            }
        }

        usage = GPUReader.usageValue(utilization: found)
        if usage < 0 {
            log.info("GPU utilization not available via IOAccelerator")
        }
    }
}
