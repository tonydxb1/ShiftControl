import Foundation
import Darwin

@main struct LiveSensors {
    static func main() {
        guard let limit = Int(CommandLine.arguments.dropFirst().first ?? "10"), limit > 0 else {
            print("Usage: LiveSensors [positive sample count]")
            exit(2)
        }
        let clock = IntelFrequency()
        let temp = CPUTemperature()
        _ = clock.readGHz()
        var clocks = 0, temperatures = 0
        for i in 1...limit {
            usleep(1_000_000)
            let f = clock.readGHz(), t = temp.read()
            var lpm: Int32 = -1
            var size = MemoryLayout.size(ofValue: lpm)
            let known = sysctlbyname("machdep.xcpm.lpm_enabled", &lpm, &size, nil, 0) == 0 &&
                        size == 4 && (0...1).contains(lpm)
            let frequency = f.map { String(format: "%.3f GHz", $0) } ?? "frequency unavailable"
            let temperature = t.map { String(format: "%.1f °C", $0) } ?? "temperature unavailable"
            let source = temp.keys.isEmpty ? "no CPU key" : temp.keys.joined(separator: ",")
            print("\(i)   \(frequency) (\(clock.threadCount) threads)   \(temperature) (\(source))   Low power \(known ? String(lpm) : "unavailable")")
            if f != nil { clocks += 1 }
            if t != nil { temperatures += 1 }
            fflush(stdout)
        }
        print("Frequency \(clocks)/\(limit), temperature \(temperatures)/\(limit)")
        exit(clocks > 0 && temperatures > 0 ? 0 : 1)
    }
}
