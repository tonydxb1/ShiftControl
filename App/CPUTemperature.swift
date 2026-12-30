import Foundation
import IOKit

/// Read only CPU sensors. Call from one serial queue.
final class CPUTemperature {
    private var port: io_connect_t = 0
    private var sensors = Sensors()
    private(set) var keys: [String] = []
    var isProximity: Bool { keys == ["TC0P"] }

    deinit { disconnect() }

    private func disconnect() {
        if port != 0 { IOServiceClose(port); port = 0 }
        sensors = Sensors()
        keys.removeAll()
    }

    private func connect() -> Bool {
        // A null port selects the default IOKit port, including before macOS 12.
        let service = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return false }
        port = connection
        return true
    }

    private enum ReadCommand: UInt8 { case bytes = 5, keyInfo = 9 }

    private func readPacket(_ command: ReadCommand, key: String, length: UInt8 = 0) -> [UInt8]? {
        // AppleSMC uses an 80-byte SMCKeyData packet on x86_64.
        guard key.utf8.count == 4 else { return nil }
        var request = [UInt8](repeating: 0, count: 80)
        for (i,c) in key.utf8.reversed().enumerated() { request[i] = c }
        request[42] = command.rawValue
        request[28] = length
        var reply = [UInt8](repeating: 0, count: 80)
        var size = 80
        let status = IOConnectCallStructMethod(port, 2, &request, 80, &reply, &size)
        guard status == KERN_SUCCESS, size == 80, reply[40] == 0 else { return nil }
        return reply
    }

    enum Format: UInt8 {
        case sp78 = 2, flt = 4

        init?(info: [UInt8]) {
            // Validate both the little-endian length and the four-character type.
            guard info.count == 80, info[29..<32].allSatisfy({ $0 == 0 }) else { return nil }
            let type = String(decoding: info[32..<36].reversed(), as: UTF8.self)
            switch (info[28],type) {
            case (2, "sp78"): self = .sp78
            case (4, "flt "), (4, "flt\0"): self = .flt
            default: return nil
            }
        }

        func decode(_ packet: [UInt8]) -> Double? {
            guard packet.count == 80 else { return nil }
            switch self {
            case .sp78:
                return CPUTemperature.decode(high: packet[48], low: packet[49])
            case .flt:
                let bits = packet[48..<52].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                let celsius = Double(Float(bitPattern: bits))
                return (1...115).contains(celsius) ? celsius : nil
            }
        }
    }

    static func decode(high: UInt8, low: UInt8) -> Double? {
        // sp78 is signed, big-endian and scaled by 256.
        let bits = UInt16(high) << 8 | UInt16(low)
        let celsius = Double(Int16(bitPattern: bits)) / 256
        return (1...115).contains(celsius) ? celsius : nil
    }

    // Prefer package PECI, die, then filtered die. Older SMCs can expose only
    // individual cores, with zero- or one-based numbering and either case.
    // Never mix proximity, heatsink or fan-control values into a CPU sample.
    // https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCKeys.txt
    private static let candidates = [
        ["TCXC"], ["TC0D"], ["TC0E"],
        (0...8).flatMap { ["TC\($0)C", "TC\($0)c"] }
    ]

    static func discover(_ read: (String) -> Double?) -> (keys: [String], value: Double)? {
        for group in candidates {
            let readings = group.compactMap { key in read(key).map { (key, $0) } }
            if let hottest = readings.map({ $0.1 }).max() {
                return (readings.map { $0.0 }, hottest)
            }
        }
        return nil
    }

    // Cache metadata, never the set of keys that happened to return a valid
    // value on the first poll. A package sensor or core can recover after wake
    // while other sensors continue reporting. Throttle absent-key lookups.
    struct Sensors {
        private var formats: [String:Format] = [:]
        private var retryAt: [String:TimeInterval] = [:]

        mutating func read(at now: TimeInterval, info: (String) -> [UInt8]?,
                           bytes: (String, UInt8) -> [UInt8]?) -> (keys: [String], value: Double)? {
            func value(_ key:String) -> Double? {
                if let retry = retryAt[key], now < retry { return nil }
                if formats[key] == nil {
                    guard let metadata = info(key), let format = Format(info: metadata) else {
                        retryAt[key] = now + 30
                        return nil
                    }
                    retryAt[key] = nil
                    formats[key] = format
                }
                guard let format = formats[key], let packet = bytes(key, format.rawValue) else { return nil }
                return format.decode(packet)
            }
            if let cpu=CPUTemperature.discover(value) { return cpu }
            // Some machines publish only a nearby sensor. The graph and
            // menu must label it separately from package or core readings.
            guard let nearby=value("TC0P") else { return nil }
            return (["TC0P"],nearby)
        }
    }

    func read() -> Double? {
        guard port != 0 || connect() else { return nil }
        let reading = sensors.read(at: ProcessInfo.processInfo.systemUptime,
                                   info: { self.readPacket(.keyInfo, key: $0) },
                                   bytes: { self.readPacket(.bytes, key: $0, length: $1) })
        guard let reading else {
            disconnect() // Reopen if every CPU sensor was lost, e.g. after sleep.
            return nil
        }
        keys = reading.keys
        return reading.value
    }
}
