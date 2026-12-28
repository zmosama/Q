import Foundation
import IOKit
import IOKit.ps

public struct Battery: Equatable, Sendable {
    public var level = 0.0
    public var charging = false, plugged = false
    public var remaining: TimeInterval?         // to empty, or to full while charging; nil while macOS is still working it out
    public var cycles: Int?
    public var watts: Double?                   // flowing out of the battery; negative while charging
    public var temp: Double?
    public init() {}

    public static func read() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = d[kIOPSCurrentCapacityKey] as? Double,
                  let top = d[kIOPSMaxCapacityKey] as? Double, top > 0 else { continue }
            var b = Battery()
            b.level = now / top
            b.charging = d[kIOPSIsChargingKey] as? Bool ?? false
            b.plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if let m = d[b.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Double, m > 0, b.charging || !b.plugged { b.remaining = m * 60 }
            let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if s != 0 {
                func n(_ k: String) -> NSNumber? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber }
                b.cycles = n("CycleCount")?.intValue
                if let a = n("Amperage")?.int64Value, let v = n("Voltage")?.doubleValue { b.watts = -Double(a) * v / 1e6 }
                b.temp = n("Temperature").map { $0.doubleValue / 100 }.flatMap { (1...90).contains($0) ? $0 : nil }
                IOObjectRelease(s)
            }
            return b
        }
        return nil
    }
}

/// What macOS's own System Information says: the battery's health as System Settings shows it, and Bluetooth accessories.
public struct Accessories: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public var id: String { name + part.en }
        public var name: String, part: Phrase, kind: String, level: Double
        public init(name: String, part: Phrase = Phrase("", ""), kind: String, level: Double) { self.name = name; self.part = part; self.kind = kind; self.level = level }
    }
    public var health: String?
    public var items: [Item] = []
    public init() {}

    public static func read() -> Accessories {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPPowerDataType", "SPBluetoothDataType", "-json"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return Accessories() }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return parse(d)
    }

    static func parse(_ d: Data) -> Accessories {
        var out = Accessories()
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return out }
        for p in o["SPPowerDataType"] as? [[String: Any]] ?? [] {
            if let h = (p["sppower_battery_health_info"] as? [String: Any])?["sppower_battery_health_maximum_capacity"] as? String { out.health = h }
        }
        let parts = [("device_batteryLevelMain", Phrase("", "")), ("device_batteryLevelLeft", Phrase("left", "شمال")),
                     ("device_batteryLevelRight", Phrase("right", "يمين")), ("device_batteryLevelCase", Phrase("case", "العلبة"))]
        for c in o["SPBluetoothDataType"] as? [[String: Any]] ?? [] {
            for device in c["device_connected"] as? [[String: Any]] ?? [] {
                for (name, v) in device {
                    guard let v = v as? [String: Any] else { continue }
                    for (key, part) in parts {
                        guard let s = v[key] as? String, let n = Double(s.filter(\.isNumber)) else { continue }
                        out.items.append(Item(name: name, part: part, kind: v["device_minorType"] as? String ?? "", level: n / 100))
                    }
                }
            }
        }
        return out
    }
}
