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
        let support=SystemInfo.support
        switch TurboStatus.current() {
        case .available(let base,let peak,let disabled):
            print("Turbo Boost   \(disabled ? "Base cap active" : "Cap available") • \(base) MHz base, \(peak) MHz normal ceiling")
        case .unavailable(let reason): print("Turbo Boost   \(reason)")
        }
        if support.supported {
            print("Speed Shift   Candidate • live table unverified")
            print("              Read EPP in the app to verify the live macOS table.")
        } else {
            print("Speed Shift   \(support.eppReason)")
            if support.canInspectOverride {
                print("              Optional read-only table inspection is available in the app.")
            }
        }
        guard SystemInfo.intelMacBookPro else { return }
        print("CPU flags     \(shiftCPUOffersEPP() ? "HWP and EPP" : "no hardware EPP")")
        var profiles=[CChar](repeating:0,count:384)
        shiftDescribeAppleProfiles(&profiles,profiles.count)
        print("Profiles      \(String(cString:profiles))")
        func state(_ key:String) -> String {
            SystemInfo.int("machdep.xcpm."+key).map(String.init) ?? "unavailable"
        }
        let revision=SystemInfo.revision.map(String.init) ?? "unavailable"
        let device=shiftXCPMDevicePresent() ? "present" : "unavailable"
        let overrideValue=support.systemOverride.map(String.init) ?? state("epp_override")
        print("XCPM          device \(device), live profile revision \(revision)")
        print("              mode \(state("mode")), PCPS \(state("pcps_mode")), live EPP override \(overrideValue)")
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
            let label=sensor.isProximity ? "CPU proximity " : "Temperature   "
            print(label+String(format:"%.1f °C",temperature)+" (\(sensor.keys.joined(separator:", ")))")
        } else {
            print("Temperature   unavailable")
        }
    }
}
