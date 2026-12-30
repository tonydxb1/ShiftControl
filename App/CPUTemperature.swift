import IOKit

/// Read the Intel CPU PECI sensor on MacBookPro16,1. Call from one serial queue.
/// Return nil instead of showing an old sample, zero or a nearby board temperature.
final class CPUTemperature {
    private var port: io_connect_t = 0

    deinit { disconnect() }

    private func disconnect() {
        if port != 0 { IOServiceClose(port); port = 0 }
    }

    private func connect() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return false }
        port = connection
        // Check the sensor type once per connection. AppleSMC metadata is little-endian.
        guard let info = readPacket(.keyInfo), info[28..<32].elementsEqual([2,0,0,0]),
              info[32..<36].reversed().elementsEqual("sp78".utf8) else {
            disconnect()
            return false
        }
        return true
    }

    private enum ReadCommand: UInt8 { case bytes = 5, keyInfo = 9 }

    private func readPacket(_ command: ReadCommand) -> [UInt8]? {
        // AppleSMC uses an 80-byte SMCKeyData packet on x86_64. Only the two
        // read operations are supported here, and only for the TCXC key.
        var request = [UInt8](repeating: 0, count: 80)
        for (i,c) in "TCXC".utf8.reversed().enumerated() { request[i] = c }
        request[42] = command.rawValue
        if command == .bytes { request[28] = 2 }
        var reply = [UInt8](repeating: 0, count: 80)
        var size = 80
        let status = IOConnectCallStructMethod(port, 2, &request, 80, &reply, &size)
        guard status == KERN_SUCCESS, size == 80, reply[40] == 0 else { return nil }
        return reply
    }

    static func decode(high: UInt8, low: UInt8) -> Double? {
        // sp78 is signed, big-endian and scaled by 256.
        let bits = UInt16(high) << 8 | UInt16(low)
        let celsius = Double(Int16(bitPattern: bits)) / 256
        return (1...115).contains(celsius) ? celsius : nil
    }

    func read() -> Double? {
        guard port != 0 || connect() else { return nil }
        guard let sample = readPacket(.bytes) else {
            disconnect() // Reopen after a lost connection, e.g. following sleep.
            return nil
        }
        return Self.decode(high: sample[48], low: sample[49])
    }
}
