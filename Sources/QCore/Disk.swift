import Foundation
import IOKit

public struct DiskSample: Equatable, Sendable {
    public struct Volume: Identifiable, Equatable, Sendable {
        public var id: String { path }
        public var name: String, path: String, total: Int64, free: Int64, removable: Bool
        public var used: Double { total > 0 ? 1 - Double(free) / Double(total) : 0 }
        public init(name: String, path: String, total: Int64, free: Int64, removable: Bool) { self.name = name; self.path = path; self.total = total; self.free = free; self.removable = removable }
    }
    public var volumes: [Volume] = []           // the Mac's own disk first
    public var read = 0.0, write = 0.0          // bytes per second, all disks together
    public init() {}
}

public final class DiskReader {
    private var last: (at: Date, read: UInt64, write: UInt64)?
    private var volumes: (at: Date, list: [DiskSample.Volume]) = (.distantPast, [])
    public init() {}

    public func read() -> DiskSample {
        var s = DiskSample()
        let now = Date(), c = Self.counters()
        if let l = last, c.read >= l.read, c.write >= l.write, now.timeIntervalSince(l.at) < 5 {
            let dt = max(0.2, now.timeIntervalSince(l.at))
            s.read = Double(c.read - l.read) / dt; s.write = Double(c.write - l.write) / dt
        }
        last = (now, c.read, c.write)
        if now.timeIntervalSince(volumes.at) > 10 { volumes = (now, Self.mounted()) }
        s.volumes = volumes.list
        return s
    }

    static func counters() -> (read: UInt64, write: UInt64) {
        var it: io_iterator_t = 0, r: UInt64 = 0, w: UInt64 = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS else { return (0, 0) }
        defer { IOObjectRelease(it) }
        while case let d = IOIteratorNext(it), d != 0 {
            defer { IOObjectRelease(d) }
            // a mounted disk image is a file on the real disk: what it reads is counted there already
            var parent: io_registry_entry_t = 0
            if IORegistryEntryGetParentEntry(d, kIOServicePlane, &parent) == KERN_SUCCESS {
                let kind = IOObjectCopyClass(parent)?.takeRetainedValue() as String? ?? ""
                IOObjectRelease(parent)
                if kind.contains("DiskImage") { continue }
            }
            guard let s = IORegistryEntryCreateCFProperty(d, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
            r += (s["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0; w += (s["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return (r, w)
    }

    static func mounted() -> [DiskSample.Volume] {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsRootFileSystemKey, .volumeIsInternalKey]
        // a network drive that went away would hang the reading of its size: only its "local" flag is asked for first
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []).compactMap { u in
            let root = u.path == "/"
            guard (try? u.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true, let v = try? u.resourceValues(forKeys: keys),
                  root || v.volumeIsReadOnly != true, let total = v.volumeTotalCapacity, total > 0 else { return nil }
            // the first is Finder's figure; other kinds of disk give 0 for it
            let free = v.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil } ?? Int64(v.volumeAvailableCapacity ?? 0)
            return .init(name: v.volumeName ?? u.lastPathComponent, path: u.path, total: Int64(total), free: free, removable: v.volumeIsInternal != true)
        }.sorted { ($0.path == "/" ? 0 : 1, $0.name) < ($1.path == "/" ? 0 : 1, $1.name) }
    }
}
