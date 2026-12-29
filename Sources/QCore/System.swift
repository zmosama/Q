import CoreWLAN
import CSensors
import Darwin
import Foundation
import IOKit
import SystemConfiguration

public struct SystemSample: Equatable, Sendable {
    public var cpu = 0.0                 // 0…1
    public var gpu: Double?
    public var ramUsed: UInt64 = 0
    public var ramTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    /// 1 normal, 2 warning, 4 critical (the kernel's own memory-pressure level).
    public var ramPressure = 1
    public var cpuTemp: Double?
    public var cpuTempMax: Double?
    public var gpuTemp: Double?
    public var ramTemp: Double?
    public var cores: [Double] = []      // efficiency cores first, the kernel's order
    public var ramApp: UInt64 = 0, ramWired: UInt64 = 0, ramCompressed: UInt64 = 0, ramCached: UInt64 = 0, swap: UInt64 = 0
    public var gpuMemory: UInt64?
    public var batteryTemp: Double?
    public var ramFraction: Double { ramTotal == 0 ? 0 : Double(ramUsed) / Double(ramTotal) }
    public init() {}
}

public final class SystemReader {
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var temps: (at: Date, t: ns_temps_t)?
    public init() {}

    public static let gpuCores = accelerator { IORegistryEntryCreateCFProperty($0, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber }?.intValue

    /// `full` also reads what only the open panel shows.
    public func read(full: Bool = true, gpu wanted: Bool = false) -> SystemSample {
        var s = SystemSample()
        s.cpu = cpu()
        memory(&s)
        guard full else { if wanted { gpu(&s) }; return s }
        gpu(&s)
        s.cores = cores()
        // well over a hundred sensors, asked one by one, for figures that move slowly
        if temps.map({ Date().timeIntervalSince($0.at) > 4.5 }) ?? true { temps = (Date(), ns_read_temps()) }
        let t = temps!.t
        func ok(_ v: Double) -> Double? { v > 0 ? v : nil }
        s.cpuTemp = ok(t.cpu); s.cpuTempMax = ok(t.cpu_max); s.gpuTemp = ok(t.gpu); s.ramTemp = ok(t.ram)
        s.batteryTemp = ok(t.battery)
        return s
    }

    private func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(Self.host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks   // user, system, idle, nice
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3), total = busy + UInt64(t.2)
        defer { lastTicks = (busy, total) }
        guard let l = lastTicks, total > l.total, busy >= l.busy else { return 0 }
        return Double(busy - l.busy) / Double(total - l.total)
    }

    private static let host = mach_host_self()
    private static let page = UInt64(getpagesize())

    private var lastCores: [(busy: UInt64, total: UInt64)] = []
    private var coresAt = Date.distantPast

    private func cores() -> [Double] {
        var n: natural_t = 0, info: processor_info_array_t?, count: mach_msg_type_number_t = 0
        guard host_processor_info(Self.host, PROCESSOR_CPU_LOAD_INFO, &n, &info, &count) == KERN_SUCCESS, let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(count) * 4) }
        let now = (0..<Int(n)).map { i -> (busy: UInt64, total: UInt64) in
            let t = (0..<4).map { UInt64(UInt32(bitPattern: info[i * 4 + $0])) }   // user, system, idle, nice
            return (t[0] + t[1] + t[3], t.reduce(0, +))
        }
        // read only while the panel is open: an older reading would average over all the time it was shut
        let fresh = Date().timeIntervalSince(coresAt) < 5
        defer { lastCores = now; coresAt = Date() }
        guard fresh, lastCores.count == now.count else { return now.map { _ in 0 } }
        return zip(now, lastCores).map { $0.total > $1.total && $0.busy >= $1.busy ? Double($0.busy - $1.busy) / Double($0.total - $1.total) : 0 }
    }

    /// "Used" is Activity Monitor's: app memory + wired + compressed.
    private func memory(_ s: inout SystemSample) {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(Self.host, HOST_VM_INFO64, $0, &count) }
        }
        var level: Int32 = 1, size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        s.ramPressure = Int(level)
        var swap = xsw_usage()
        size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        s.swap = swap.xsu_used
        guard kr == KERN_SUCCESS else { return }
        let page = Self.page, purgeable = UInt64(vm.purgeable_count)
        s.ramApp = (UInt64(vm.internal_page_count) - min(purgeable, UInt64(vm.internal_page_count))) * page
        s.ramWired = UInt64(vm.wire_count) * page
        s.ramCompressed = UInt64(vm.compressor_page_count) * page
        s.ramCached = (UInt64(vm.external_page_count) + purgeable) * page
        s.ramUsed = s.ramApp + s.ramWired + s.ramCompressed
    }

    private func gpu(_ s: inout SystemSample) {
        let stats = Self.accelerator { IORegistryEntryCreateCFProperty($0, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] }
        s.gpu = (stats?["Device Utilization %"] as? NSNumber).map { $0.doubleValue / 100 }
        s.gpuMemory = (stats?["In use system memory"] as? NSNumber)?.uint64Value
    }

    /// The first answer from the Mac's GPUs.
    static func accelerator<T>(_ ask: (io_object_t) -> T?) -> T? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        while case let o = IOIteratorNext(it), o != 0 {
            defer { IOObjectRelease(o) }
            if let a = ask(o) { return a }
        }
        return nil
    }
}

public struct NetworkSample: Equatable, Sendable {
    public enum Link: Sendable { case wifi, cable, none }
    public var link: Link = .none
    public var name = ""                 // the adapter's name in System Settings
    public var ssid: String?
    public var linkSpeed: Double = 0     // bits per second
    public var vpn = false
    public var interface = "", address = ""
    public var down = 0.0                // bytes per second
    public var up = 0.0
    public init() {}
}

public final class NetworkReader {
    private var last: (at: Date, ports: [String: Counters])?
    /// Physical bytes sent since launch: what the upload tracker checks a file's progress against.
    public private(set) var sent: UInt64 = 0
    /// Tests upload to a local server, so loopback has to count there.
    private let countLoopback = ProcessInfo.processInfo.environment["Q_COUNT_LOOPBACK"] == "1"
    /// The Mac's hardware ports. Listing them walks the whole registry, so only when one comes or goes.
    private var ports: (at: Date, names: Set<String>, all: [String: (name: String, wifi: Bool)])?
    /// Which port carries the traffic, its name, speed and address: the open panel's business.
    private var link: (at: Date, sample: NetworkSample)?
    public init() {}

    /// `full` looks at the connection every time; without it, only now and then, and the counters every time.
    public func read(full: Bool = true) -> NetworkSample {
        var raw = [ns_if_t](repeating: ns_if_t(), count: 64)
        let n = Int(ns_interfaces(&raw, 64))
        var counters: [String: ns_if_t] = [:]
        for i in raw.prefix(n) {
            counters[withUnsafeBytes(of: i.name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }] = i
        }

        // hardware ports only: a VPN's utun would count the same bytes twice
        let now = Date(), names = Set(counters.keys.filter { $0.hasPrefix("en") })
        if ports.map({ $0.names != names || now.timeIntervalSince($0.at) > 120 }) ?? true {
            var found: [String: (name: String, wifi: Bool)] = [:]
            for i in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
                guard let bsd = SCNetworkInterfaceGetBSDName(i) as String?, bsd.hasPrefix("en") else { continue }
                found[bsd] = (SCNetworkInterfaceGetLocalizedDisplayName(i) as String? ?? bsd,
                              SCNetworkInterfaceGetInterfaceType(i) == kSCNetworkInterfaceTypeIEEE80211)
            }
            ports = (now, names, found)
            link = nil
        }
        let ports = ports!.all
        var s = link?.sample ?? NetworkSample()
        if link.map({ full || now.timeIntervalSince($0.at) > 10 }) ?? true {
            s = connection(ports, counters)
            link = (now, s)
        }

        let counted = counters.filter { ports[$0.key] != nil || (countLoopback && $0.key == "lo0") }
            .mapValues { Counters(rx: $0.rx, tx: $0.tx, rxPackets: $0.rx_packets, txPackets: $0.tx_packets) }
        if let l = last {
            let dt = max(now.timeIntervalSince(l.at), 0.1)
            let moved = Self.moved(from: l.ports, to: counted)
            s.down = Double(moved.rx) / dt
            s.up = Double(moved.tx) / dt
            sent += moved.tx
        }
        last = (now, counted)
        return s
    }

    private func connection(_ ports: [String: (name: String, wifi: Bool)], _ counters: [String: ns_if_t]) -> NetworkSample {
        var s = NetworkSample()
        let store = SCDynamicStoreCreate(nil, "Q" as CFString, nil, nil)
        let global = store.flatMap { SCDynamicStoreCopyValue($0, "State:/Network/Global/IPv4" as CFString) } as? [String: Any]
        var primary = global?["PrimaryInterface"] as? String
        if let p = primary, ports[p] == nil {
            // the services in the Mac's own order, each with its interface and whether it has a way out
            let order = (store.flatMap { SCDynamicStoreCopyValue($0, "Setup:/Network/Global/IPv4" as CFString) } as? [String: Any])?["ServiceOrder"] as? [String] ?? []
            let services = order.compactMap { id -> (interface: String, routed: Bool)? in
                let v = store.flatMap { SCDynamicStoreCopyValue($0, "State:/Network/Service/\(id)/IPv4" as CFString) } as? [String: Any]
                return (v?["InterfaceName"] as? String).map { ($0, v?["Router"] != nil) }
            }
            let keys = store.flatMap { SCDynamicStoreCopyKeyList($0, "State:/Network/Interface/en[0-9]+/IPv4" as CFString) } as? [String] ?? []
            let up = keys.compactMap { $0.split(separator: "/").dropLast().last.map(String.init) }
            (primary, s.vpn) = Self.under(p, services: services, up: up, ports: ports.mapValues(\.wifi))
        }
        if let p = primary, let port = ports[p] {
            s.link = port.wifi ? .wifi : .cable
            s.name = port.name
            s.interface = p
            let ip = store.flatMap { SCDynamicStoreCopyValue($0, "State:/Network/Interface/\(p)/IPv4" as CFString) } as? [String: Any]
            s.address = (ip?["Addresses"] as? [String])?.first ?? ""
            s.linkSpeed = Double(counters[p]?.baud ?? 0)
            if port.wifi, let w = CWWiFiClient.shared().interface(withName: p) {
                s.ssid = w.ssid()        // nil unless the app has Location permission
                if w.transmitRate() > 0 { s.linkSpeed = w.transmitRate() * 1_000_000 }
            }
        }
        return s
    }
}

extension NetworkReader {
    /// The traffic's way out is not one of the Mac's ports (a VPN's tunnel, a bridge, a VLAN): the port that carries
    /// it underneath, and whether it is a VPN. `services` are in the Mac's own order, `up` the ports with an address,
    /// `ports` says of each whether it is Wi-Fi.
    static func under(_ primary: String, services: [(interface: String, routed: Bool)], up: [String], ports: [String: Bool]) -> (port: String?, vpn: Bool) {
        let vpn = ["utun", "ipsec", "ppp"].contains { primary.hasPrefix($0) }      // a bridge or a VLAN is not one
        // the first service that has a way out; failing that a cable before Wi-Fi
        let routed = services.first { $0.routed && ports[$0.interface] != nil }?.interface
        let live = up.filter { ports[$0] != nil }
        return (routed ?? live.first { ports[$0] == false } ?? live.first, vpn)
    }

    /// One port's counters. The packet counts are nought where they are not known.
    struct Counters: Equatable {
        var rx: UInt64, tx: UInt64, rxPackets: UInt64 = 0, txPackets: UInt64 = 0
    }

    /// Port by port: an adapter that was plugged in, pulled out or reset must not hide or invent traffic of the others.
    static func moved(from old: [String: Counters], to new: [String: Counters]) -> (rx: UInt64, tx: UInt64) {
        new.reduce(into: (rx: UInt64(0), tx: UInt64(0))) { sum, port in
            guard let o = old[port.key] else { return }
            let n = port.value
            sum.rx += step(o.rx, n.rx, packets: (o.rxPackets, n.rxPackets)); sum.tx += step(o.tx, n.tx, packets: (o.txPackets, n.txPackets))
        }
    }

    /// Each direction by itself. macOS starts a byte counter over every 4 GB, which is not a reset, and the packets
    /// tell the two apart at any speed: a counter that only started over leaves them counting on, far enough to have
    /// carried those bytes, while an adapter that was reset starts them from nothing too. Without packet counts, a
    /// fall is a counter starting over only when it explains no more than a gigabyte.
    static func step(_ old: UInt64, _ new: UInt64, packets: (old: UInt64, new: UInt64) = (0, 0)) -> UInt64 {
        if new >= old { return new - old }
        guard old <= UInt64(UInt32.max) else { return 0 }
        let wrapped = new + (1 << 32) - old
        guard packets.old > 0 || packets.new > 0 else { return wrapped <= 1 << 30 ? wrapped : 0 }
        // no packet holds more than 64 KB, also where the adapter splits them up itself
        return packets.new > packets.old && packets.new - packets.old >= (wrapped + 65_535) / 65_536 ? wrapped : 0
    }
}

/// Whether the network is busy enough to be a transfer rather than background chatter. Steady, so it does not blink:
/// it takes two busy readings to start and three quiet ones to stop.
public struct TransferDetector: Sendable {
    public enum Direction: Sendable { case down, up }
    public private(set) var current: Direction?
    private var busy = 0, quiet = 0
    public init() {}

    public mutating func update(down: Double, up: Double) {
        let top = max(down, up)
        if top >= 500_000 { busy += 1; quiet = 0 } else { busy = 0; quiet = top < 250_000 ? quiet + 1 : 0 }
        if quiet >= 3 { current = nil }
        guard busy >= 2 || (current != nil && top >= 500_000) else { return }
        // a download's acknowledgements and small swings do not turn the arrow round
        switch current {
        case nil: current = down >= up ? .down : .up
        case .down: if up > down * 1.5 { current = .up }
        case .up: if down > up * 1.5 { current = .down }
        }
    }
}
