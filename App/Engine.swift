import Foundation
import Darwin
import IOKit.ps

enum Supply:String {
    case battery, adapter
    var description:String { self == .battery ? "battery" : "AC power" }
    // Keep source resolution in sync with Helper/Supply.h. A missing or
    // offline battery snapshot is transiently unknown during power changes.
    fileprivate static func batterySnapshot() -> (supply:Supply, details:[String:Any])? {
        guard let snapshot=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list=IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {return nil}
        for item in list {
            guard let desc=IOPSGetPowerSourceDescription(snapshot,item)?.takeUnretainedValue() as? [String:Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  desc[kIOPSIsPresentKey] == nil || desc[kIOPSIsPresentKey] as? Bool == true,
                  let state=desc[kIOPSPowerSourceStateKey] as? String else {continue}
            switch state {
            case kIOPSBatteryPowerValue: return (.battery,desc)
            case kIOPSACPowerValue: return (.adapter,desc)
            default: continue
            }
        }
        return nil
    }
    static func active() -> Supply? { batterySnapshot()?.supply }
}

enum TurboStatus:Equatable {
    case unavailable(String)
    case available(base:Int, peak:Int, disabled:Bool)

    static func current() -> Self {
        var base:Int32=0, peak:Int32=0, flag:Int32 = -1
        if let message=shiftTurboStatus(&base,&peak,&flag) {
            return .unavailable(String(cString:message))
        }
        guard base>=800,peak>base,peak<=6000,base%100==0,peak%100==0,flag==0 || flag==1 else {
            return .unavailable("Cannot verify the current CPU limit.")
        }
        return .available(base:Int(base),peak:Int(peak),disabled:flag==1)
    }
    var disabled:Bool? {
        if case .available(_,_,let disabled)=self { return disabled }
        return nil
    }
    var summary:String {
        switch self {
        case .unavailable(let reason): return reason
        case .available(let base,let peak,let disabled):
            let speed=String(format:"%.2f GHz",Double(base)/1000)
            let normal=String(format:"%.2f GHz",Double(peak)/1000)
            return (disabled ? "Capped at \(speed). Turn off to restore the \(normal) ceiling." :
                        "Limit CPU speed to its \(speed) base frequency.") +
                " Applies to battery and AC until turned off or reset by macOS. EPP and Low Power Mode stay unchanged."
        }
    }
    func accepts(_ response:String, disabling:Bool) -> Bool {
        guard case .available(let base,let peak,let wasDisabled)=self, disabling != wasDisabled else {return false}
        let fields=response.trimmingCharacters(in:.newlines).components(separatedBy:" ")
        guard fields.count==4,fields[0]=="TURBO",fields[1]==(disabling ? "capped" : "normal"),
              fields[2]==String(disabling ? base : peak),let minimum=Int(fields[3]),
              fields[3]==String(minimum),minimum>0,minimum<base,minimum%100==0 else {return false}
        return true
    }
}

// A CPU service that is still starting at login, suspended on wake or under
// a temporary system override must not disable the dashboard for the session.
struct ControlSupport: Equatable {
    let factoryEPP: Int?
    let eppReason: String
    let lowPowerSupported: Bool
    let systemOverride: Int?
    let canInspectOverride: Bool
    var supported: Bool { factoryEPP != nil }

    init(factoryEPP:Int?, eppReason:String, lowPowerSupported:Bool, systemOverride:Int?=nil,
         canInspectOverride:Bool=false) {
        self.lowPowerSupported=lowPowerSupported
        if let n=systemOverride, (1...255).contains(n) {
            self.factoryEPP=nil
            self.systemOverride=n
            self.canInspectOverride=canInspectOverride
            self.eppReason="macOS reports an EPP override of \(n). ShiftControl pauses EPP changes until the override clears."
        } else {
            self.factoryEPP=factoryEPP
            self.systemOverride=nil
            self.canInspectOverride=false
            self.eppReason=eppReason
        }
    }

    static func probe(knownPower: Bool? = nil) -> ControlSupport {
        let power = knownPower ?? shiftPowerSupported()
        var value: Int32 = -1, overrideValue: Int32 = -1
        if let message = shiftEPPStatus(&value,&overrideValue) {
            return ControlSupport(factoryEPP:nil,eppReason:String(cString:message),lowPowerSupported:power,
                                  systemOverride:Int(overrideValue),
                                  canInspectOverride:overrideValue>0 && shiftCanInspectOverride(overrideValue))
        }
        return ControlSupport(factoryEPP:Int(value),eppReason:"",lowPowerSupported:power)
    }
}

// One coherent snapshot for the main thread and background admin operations.
// Probes run serially off the UI thread after the initial launch check.
private final class SupportCache {
    private let lock = NSLock()
    private var value = ControlSupport.probe()
    func read() -> ControlSupport {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
    func replace(_ next:ControlSupport) {
        lock.lock()
        value = next
        lock.unlock()
    }
}

struct PolicyEvidence {
    // A boot-scoped revision can survive sleep even when macOS drops EPP.
    // The local cache and a boot helper record both need post-wake evidence.
    static func current(_ verifiedAt:TimeInterval?, since wake:TimeInterval?, now:TimeInterval) -> Bool {
        guard let time=verifiedAt, time.isFinite, time>0, time<=now+1 else {return false}
        return time >= (wake ?? 0)
    }
    // Administrator prompts and replies can span sleep. Delivery time alone
    // cannot establish whether the helper read the policy after the wake.
    static func acceptsReply(_ revision:Int, currentRevision:Int?, mode:Int?, pcps:Int?, overrideValue:Int?,
                             requestedAt:TimeInterval, since boundary:TimeInterval?, now:TimeInterval) -> Bool {
        revision>0 && revision==currentRevision && mode==1 && pcps==0 && overrideValue==0 &&
        current(requestedAt,since:boundary,now:now)
    }
}

enum SystemInfo {
    static func text(_ key: String) -> String? {
        var count = 0
        guard sysctlbyname(key,nil,&count,nil,0) == 0, count > 0, count < 2048 else { return nil }
        var bytes = [CChar](repeating: 0, count: count + 1)
        guard sysctlbyname(key,&bytes,&count,nil,0) == 0 else { return nil }
        return String(cString: bytes)
    }
    static func int(_ key: String) -> Int? {
        var x: Int32 = 0
        var count = MemoryLayout.size(ofValue: x)
        guard sysctlbyname(key, &x, &count, nil, 0) == 0, count == 4 else { return nil }
        return Int(x)
    }
    static var revision: Int? { int("machdep.xcpm.vectors_loaded_count") }
    static let build = text("kern.osversion") ?? "Unknown"
    static let machine = text("hw.model") ?? "Unknown Mac"
    static let cpu = text("machdep.cpu.brand_string") ?? "Unknown processor"
    static let intelMacBookPro = shiftIntelNotebook()
    private static let cache = SupportCache()
    static var support: ControlSupport { cache.read() }
    static func publish(_ next:ControlSupport) { cache.replace(next) }
    static var factoryEPP: Int? { support.factoryEPP }
    static var supported: Bool { support.supported }
    static var eppReason: String { support.eppReason }
    static var lowPowerSupported: Bool { support.lowPowerSupported }
    static var livePower: Bool? {
        guard let value=int("machdep.xcpm.lpm_enabled"), value==0 || value==1 else { return nil }
        return value==1
    }
    static let step = text("machdep.cpu.features")?.split(separator: " ").contains("EST") ?? false
    static let threads = int("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount
    static let cores = int("hw.physicalcpu")
    static var title: String {
        cpu.components(separatedBy: " CPU @").first!.replacingOccurrences(of:"(TM)",with:"").replacingOccurrences(of:"(R)",with:"")
    }
    static var details: String {
        var info = [String]()
        if let n = cores { info.append("\(n) cores") }
        info.append("\(threads) threads")
        if let suffix=cpu.components(separatedBy:" @ ").dropFirst().first,
           suffix.hasSuffix("GHz"), let ghz=Double(suffix.dropLast(3)), ghz>0 && ghz<10 {
            info.append(String(format:"%.2f GHz base",ghz))
        }
        return info.joined(separator:"   ·   ")
    }
    static func batterySymbol(ac:Bool,level:Int?) -> String {
        if ac {
            if level != nil { return "battery.100.bolt" }
            if #available(macOS 12.0, *) { return "powerplug" }
            return "bolt.fill"
        }
        if #available(macOS 12.0, *) { return "battery.\(level ?? 50)" }
        return level==0 ? "battery.0" : level==25 ? "battery.25" : "battery.100"
    }
    static func battery() -> (supply:Supply?, display:(String,String)) {
        guard let (supply,desc)=Supply.batterySnapshot() else { return (nil,("Power unknown","questionmark.circle")) }
        let ac = supply == .adapter
        guard let now=desc[kIOPSCurrentCapacityKey] as? Int,
              let max=desc[kIOPSMaxCapacityKey] as? Int, max>0 else {
            return (supply,(ac ? "AC power" : "Battery",batterySymbol(ac:ac,level:nil)))
        }
        let pct=min(100,Swift.max(0,Int((Double(now)*100 / Double(max)).rounded())))
        let level=[0,25,50,75,100][(pct+12)/25]
        return (supply,("\(ac ? "AC power" : "Battery")  \(pct)%",batterySymbol(ac:ac,level:level)))
    }
}

final class LoadSampler {
    private var previous: [[UInt32]] = []
    func read() -> [Double] {
        var cpus: natural_t = 0
        var buffer: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_,host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpus, &buffer, &count) == KERN_SUCCESS,
              let data = buffer else { return [] }
        defer {
            vm_deallocate(mach_task_self_,vm_address_t(bitPattern:data),vm_size_t(count)*vm_size_t(MemoryLayout<integer_t>.stride))
        }
        guard cpus > 0 && cpus <= 256 && count >= cpus*4 else { return [] }
        var rows: [[UInt32]] = []
        for i in 0..<Int(cpus) {
            rows.append((0..<4).map { UInt32(bitPattern:data[i*4+$0]) })
        }
        defer { previous = rows }
        guard rows.count == previous.count else { return [] }
        return rows.indices.map { i in
            let changes = (0..<4).map { Double(rows[i][$0] &- previous[i][$0]) }
            let all = changes.reduce(0,+)
            return all > 0 ? 1 - changes[Int(CPU_STATE_IDLE)]/all : 0
        }
    }
}

enum Action {
    case read, restore, apply(Int), reapply(Int)
    var arguments: [String] {
        switch self {
        case .read: return ["read"]
        case .restore: return ["restore"]
        case .apply(let n): return ["apply",String(n)]
        case .reapply(let n): return ["reapply",String(n)]
        }
    }
}
enum ControlError: LocalizedError {
    case cancelled
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .cancelled: return "Authorization cancelled."
        case .failed(let reason): return reason
        }
    }
}
struct Reading: Codable, Equatable {
    let levels: [Int]
    let revision: Int
    var value: Int { levels[0] }
    func matchesFactory(_ epp:Int?) -> Bool {
        guard let n=epp, (1...255).contains(n) else {return false}
        return levels == [n,n,0,n,n,n,n,n]
    }
    var isStock: Bool { matchesFactory(SystemInfo.factoryEPP) }
    var isUniform: Bool { levels.allSatisfy { $0 == value } }
    var kind: String { isStock ? "Apple defaults" : isUniform ? "All workloads" : "Mixed workloads" }
    static func decode(_ result: String, for action: Action) throws -> Reading {
        let parts = result.split(whereSeparator: { $0.isWhitespace })
        let failure = ControlError.failed("The result could not be verified. Use Read EPP to check the current policy.")
        guard parts.count==10, parts.first=="EPP", let count=Int(parts[9]), count>0 else { throw failure }
        let levels = parts[1...8].compactMap { Int($0) }
        guard levels.count==8, levels.allSatisfy({ (0...255).contains($0) }) else { throw failure }
        let r = Reading(levels:levels,revision:count)
        switch action {
        case .apply(let n), .reapply(let n): guard r.isUniform && r.value==n else { throw failure }
        case .restore: guard r.isStock else { throw failure }
        case .read: break
        }
        return r
    }
}
// A masked table is an observation only. It cannot be decoded as a verified
// Reading, persisted in preferences, used for a preset checkmark, or applied.
struct TableSnapshot:Identifiable, Equatable {
    let systemOverride:Int
    let levels:[Int]
    let revision:Int
    var id:String { "\(systemOverride)-\(revision)" }

    static func decode(_ text:String, expecting:Int) throws -> TableSnapshot {
        let fields=text.split(whereSeparator: { $0.isWhitespace })
        let failure=ControlError.failed("The override or workload table could not be verified. Inspect it again.")
        guard fields.count==11, fields[0]=="TABLE", (1...255).contains(expecting),
              fields[1]==String(expecting), let revision=Int32(fields[10]), revision>0,
              fields[10]==String(revision) else { throw failure }
        let levels=try fields[2...9].map { field -> Int in
            guard let n=parseEPP(String(field)), field==String(n) else { throw failure }
            return n
        }
        return TableSnapshot(systemOverride:expecting,levels:levels,revision:Int(revision))
    }

    func isCurrent(_ support:ControlSupport, revision:Int?) -> Bool {
        support.canInspectOverride && support.systemOverride==systemOverride && self.revision==revision
    }
}
enum Admin {
    static func inspectTable() throws -> TableSnapshot {
        let support=SystemInfo.support
        guard support.canInspectOverride,let n=support.systemOverride else {
            throw ControlError.failed("No inspectable macOS override is active.")
        }
        return try TableSnapshot.decode(invoke(["inspect-table"]),expecting:n)
    }
    static func repairSwitch() throws -> Reading {
        guard SystemInfo.supported else {throw ControlError.failed(SystemInfo.eppReason)}
        let lines=try invoke(["switch-upgrade"]).split(whereSeparator:{ $0.isNewline })
        guard lines.count>=2, let response=lines.last,
              response=="SWITCH UPDATED" || response=="SWITCH UPDATED MANUAL" else {
            throw ControlError.failed("Auto Switch could not verify the current power assignment.")
        }
        return try Reading.decode(String(lines[lines.count-2]),for:.read)
    }
    static func setSwitching(_ rules:PowerRules?) throws {
        if let rules {
            guard SystemInfo.supported, rules.assignments.enabled else {
                throw ControlError.failed("Automatic EPP switching is unavailable.")
            }
            let result=try invoke(["switch-on"]+rules.arguments)
            guard result.trimmingCharacters(in:.whitespacesAndNewlines)=="SWITCH "+rules.arguments.joined(separator:" ") else {
                throw ControlError.failed("Could not verify the power assignments.")
            }
        } else {
            guard try invoke(["switch-off"]).trimmingCharacters(in:.whitespacesAndNewlines)=="SWITCH OFF" else {
                throw ControlError.failed("Could not verify removal of automatic switching.")
            }
        }
    }
    static func execute(_ action: Action) throws -> Reading {
        guard SystemInfo.supported else { throw ControlError.failed(SystemInfo.eppReason) }
        switch action {
        case .apply(let n), .reapply(let n):
            guard (0...255).contains(n) else { throw ControlError.failed("Enter a whole number from 0 to 255.") }
        case .read, .restore: break
        }
        return try Reading.decode(invoke(action.arguments),for:action)
    }
    static func setStartup(_ enabled:Bool) throws -> Reading? {
        if enabled {
            guard SystemInfo.supported else {throw ControlError.failed(SystemInfo.eppReason)}
            return try Reading.decode(invoke(["startup-on"]),for:.read)
        }
        guard try invoke(["startup-off"]).trimmingCharacters(in:.whitespacesAndNewlines)=="STARTUP OFF" else {
            throw ControlError.failed("Removing the startup helper could not be verified.")
        }
        return nil
    }
    static func setTurboDisabled(_ disabled:Bool, from current:TurboStatus) throws {
        guard let before=current.disabled,before != disabled else {
            throw ControlError.failed("Check the current Turbo Boost limit before changing it.")
        }
        let reply=try invoke([disabled ? "turbo-disable" : "turbo-restore"])
        guard current.accepts(reply,disabling:disabled) else {
            throw ControlError.failed("No confirmation of the CPU limit. Check the Turbo Boost switch again.")
        }
    }
    static func setPower(_ enabled:Bool, for source:Supply) throws {
        guard SystemInfo.lowPowerSupported else { throw ControlError.failed("Low Power Mode is unavailable on this Mac.") }
        let target=enabled ? "1" : "0"
        let result=try invoke(["power",source.rawValue,target])
        guard result.split(whereSeparator: { $0.isNewline }).last=="POWER \(source.rawValue) \(target)" else {
            throw ControlError.failed("Check Low Power Mode in System Settings > Battery. No confirmation was received.")
        }
    }
    private static func invoke(_ arguments:[String]) throws -> String {
        guard let bundle = Bundle.main.executableURL?.deletingLastPathComponent().deletingLastPathComponent()
            else { throw ControlError.failed("Could not find the app bundle.") }
        let helper = bundle.appendingPathComponent("Helpers/ShiftHelper")
        guard FileManager.default.isExecutableFile(atPath:helper.path)
            else { throw ControlError.failed("ShiftHelper is missing. Restore the original app bundle.") }
        // Authorization Services may not read the user's Documents folder. Stage only our
        // executable in a private directory. The authorized operation verifies its own copy.
        let fm = FileManager.default
        let folder = URL(fileURLWithPath:"/private/tmp",isDirectory:true)
            .appendingPathComponent("ShiftControl-Staging."+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:folder) }
        let staged = folder.appendingPathComponent("ShiftHelper")
        try fm.copyItem(at:helper,to:staged)
        let proc=Process(), output=Pipe(), error=Pipe()
        proc.executableURL=URL(fileURLWithPath:"/usr/bin/osascript")
        proc.arguments=["-e",authorizationScript,staged.path,helperDigest]+arguments
        proc.standardOutput=output
        proc.standardError=error
        try proc.run()
        proc.waitUntilExit()
        let out=String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        let err=String(decoding:error.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        if proc.terminationStatus != 0 {
            if err.contains("(-128)") { throw ControlError.cancelled }
            let reason = err.components(separatedBy:"ShiftControl: ").last?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            throw ControlError.failed(reason.isEmpty ? "The operation did not return a result. Read the current EPP to confirm." : String(reason.prefix(500)))
        }
        return out
    }
}

func parseEPP(_ input:String) -> Int? {
    guard !input.isEmpty, input.utf8.count<=3, input.utf8.allSatisfy({ (48...57).contains($0) }),
          let n=Int(input), (0...255).contains(n) else { return nil }
    return n
}

struct StartupRecord:Equatable {
    let boot:String
    let reading:Reading
    var modifiedAt:TimeInterval? = nil
    static func parse(_ text:String,modifiedAt:TimeInterval?=nil) -> StartupRecord? {
        let fields=text.split(separator:" ",maxSplits:2)
        guard fields.count==3, fields[0]=="SC1", UUID(uuidString:String(fields[1])) != nil,
              let r=try? Reading.decode(String(fields[2]),for:.read) else {return nil}
        let canonical="SC1 \(fields[1]) EPP "+r.levels.map(String.init).joined(separator:" ")+" \(r.revision)\n"
        guard canonical==text else { return nil }
        return StartupRecord(boot:String(fields[1]),reading:r,modifiedAt:modifiedAt)
    }
    func verifiedSinceWake(_ session:String?,_ revision:Int?,wake:TimeInterval?,now:TimeInterval) -> Bool {
        confirmed(session,revision) && PolicyEvidence.current(modifiedAt,since:wake,now:now)
    }
    func confirmed(_ session:String?, _ revision:Int?) -> Bool {
        guard let session else {return false}
        return boot==session && reading.revision==revision
    }
}
enum StartupState:Equatable {
    case off, incomplete, installed(StartupRecord)
    var exists:Bool { self != .off }
    var record:StartupRecord? { if case .installed(let r)=self {return r}; return nil }
    static func current() -> StartupState {
        let job="/Library/LaunchDaemons/local.shiftcontrol.intel.restore.plist"
        let helper="/Library/PrivilegedHelperTools/local.shiftcontrol.intel.restore"
        let dir="/private/var/db/local.shiftcontrol.intel"
        let file=dir+"/profile"
        let fm=FileManager.default
        if ![job,helper,dir].contains(where:{fm.fileExists(atPath:$0)}) {return .off}
        for path in [job,helper,dir,file] {
            guard let attrs=try? fm.attributesOfItem(atPath:path),
                  attrs[.type] as? FileAttributeType == (path == dir ? .typeDirectory : .typeRegular),
                  (attrs[.ownerAccountID] as? NSNumber)?.intValue==0,
                  let mode=(attrs[.posixPermissions] as? NSNumber)?.intValue,
                  mode & 0o022 == 0 else {return .incomplete}
        }
        guard fm.isExecutableFile(atPath:helper) else { return .incomplete }
        // The helper publishes by atomic rename. Obtain the time and the bytes
        // from the same descriptor so a replacement cannot mix two reports.
        let fd=open(file,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return .incomplete}
        defer {close(fd)}
        var info=stat()
        guard fstat(fd,&info)==0,PowerAutomation.trusted(info,directory:false),
              info.st_size>0,info.st_size<128 else {return .incomplete}
        var bytes=[UInt8](repeating:0,count:128)
        let n=read(fd,&bytes,bytes.count)
        let time=Double(info.st_mtimespec.tv_sec)+Double(info.st_mtimespec.tv_nsec)/1_000_000_000
        guard n==info.st_size,let data=String(bytes:bytes.prefix(n),encoding:.ascii),
              let record=StartupRecord.parse(data,modifiedAt:time) else {return .incomplete}
        return .installed(record)
    }
}
