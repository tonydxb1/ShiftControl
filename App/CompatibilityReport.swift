import Foundation

// Starts before NSApplication and Dashboard. No user preferences, installation,
// administrator prompt, or connection to a background helper is needed.
enum CompatibilityReport {
    static func printReport() {
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "development"
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "local"
        let os=ProcessInfo.processInfo.operatingSystemVersion
        print("ShiftControl \(version) (\(build)) • Read-only compatibility report")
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
        let count=shiftAppleProfileCount()
        print("CPU flags     \(shiftCPUOffersEPP() ? "HWP and EPP" : "no hardware EPP")")
        if count>=0 {
            print("Profiles      Board matched, \(count) compatible Apple vectors")
            func state(_ key:String) -> String {
                SystemInfo.int("machdep.xcpm."+key).map(String.init) ?? "unavailable"
            }
            print("XCPM          mode \(state("mode")), PCPS \(state("pcps_mode")), EPP override \(state("epp_override"))")
        } else {
            print("Profiles      No matching board in the EPP model list")
        }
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
