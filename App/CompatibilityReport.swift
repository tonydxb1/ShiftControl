import Foundation

// Starts before NSApplication and Dashboard. No user preferences, installation,
// administrator prompt, or connection to a background helper is needed.
enum CompatibilityReport {
    static func printReport() {
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "development"
        let os=ProcessInfo.processInfo.operatingSystemVersion
        print("ShiftControl \(version) • Read-only compatibility report")
        print("Mac model     \(SystemInfo.machine)")
        print("macOS         \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) (\(SystemInfo.build))")
        print("CPU           \(SystemInfo.cpu)")
        print("SpeedStep     \(SystemInfo.step ? "CPU reports EST" : "unavailable")")
        print("Low Power     \(SystemInfo.lowPowerSupported ? "supported" : "unavailable")")
        if let n=SystemInfo.factoryEPP {
            print("Speed Shift   Candidate • Apple base EPP \(n)")
            print("              Read EPP in the app to verify the live macOS table.")
        } else {
            print("Speed Shift   \(SystemInfo.eppReason)")
        }
        guard SystemInfo.intelMacBookPro else { return }
        let load=LoadSampler(), clock=IntelFrequency(), sensor=CPUTemperature()
        _=load.read()
        _=clock.readGHz()
        Thread.sleep(forTimeInterval:1)
        let threads=load.read()
        let ghz=clock.readGHz(), temperature=sensor.read()
        print("CPU load      \(threads.isEmpty ? "unavailable" : "\(threads.count) logical processors")")
        if let ghz {
            print(String(format:"Active speed  %.2f GHz (%d reporting threads)",ghz,clock.threadCount))
        } else {
            print("Active speed  unavailable")
        }
        if let temperature {
            print(String(format:"Temperature   %.1f °C",temperature)+" (\(sensor.keys.joined(separator:", ")))")
        } else {
            print("Temperature   unavailable")
        }
    }
}
