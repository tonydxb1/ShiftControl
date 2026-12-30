import Foundation
import Darwin

struct PowerAssignments: Equatable {
    var battery: PresetKind? = nil
    var adapter: PresetKind? = nil

    var enabled: Bool { battery != nil || adapter != nil }

    subscript(_ supply: Supply) -> PresetKind? {
        get { supply == .battery ? battery : adapter }
        set {
            if supply == .battery { battery = newValue }
            else { adapter = newValue }
        }
    }

    func rules(using presets: EPPPresets) -> PowerRules {
        PowerRules(assignments:self, battery:battery.map { presets[$0] }, adapter:adapter.map { presets[$0] })
    }
}

// These identifiers are part of the SW1 file format. They do not depend on UI order.
private extension PresetKind {
    var powerCode: String {
        switch self {
        case .performance: return "1"
        case .balanced: return "2"
        case .efficiency: return "3"
        }
    }
}

struct PowerRules: Equatable {
    let assignments: PowerAssignments
    fileprivate let battery: Int?
    fileprivate let adapter: Int?

    func value(for supply: Supply) -> Int? {
        supply == .battery ? battery : adapter
    }

    func menuStatus(for supply:Supply, verified:Reading?) -> String {
        guard let preset=assignments[supply],let value=value(for:supply) else {return "Auto · Keep current"}
        guard let verified else {return "Auto target \(value) · Unverified"}
        guard verified.isUniform else {return verified.kind}
        guard verified.value==value else {return "Auto target \(value) · Verified \(verified.value)"}
        return "Auto · \(preset.title) · EPP \(value)"
    }

    var arguments: [String] {
        [Supply.battery, .adapter].flatMap { source -> [String] in
            guard let kind = assignments[source], let value = value(for:source) else { return ["0","0"] }
            return [kind.powerCode,String(value)]
        }
    }

    static func parse(_ text: String) -> PowerRules? {
        guard text.utf8.count <= 16, text.hasSuffix("\n") else { return nil }
        let fields = text.dropLast().split(separator:" ",omittingEmptySubsequences:false)
        guard fields.count == 5, fields[0] == "SW1",
              let battery = parseEPP(String(fields[2])), let adapter = parseEPP(String(fields[4])) else { return nil }
        let assignments = PowerAssignments(
            battery:PresetKind.allCases.first { $0.powerCode == fields[1] },
            adapter:PresetKind.allCases.first { $0.powerCode == fields[3] }
        )
        guard assignments.enabled, assignments.battery != assignments.adapter || battery == adapter else { return nil }
        let parsed = PowerRules(assignments:assignments, battery:assignments.battery == nil ? nil : battery,
                                adapter:assignments.adapter == nil ? nil : adapter)
        // The round trip also rejects unknown IDs, padded values and data in disabled slots.
        let canonical = "SW1 " + parsed.arguments.joined(separator:" ") + "\n"
        return canonical == text ? parsed : nil
    }
}

enum PowerAutomation: Equatable {
    case off, installed(PowerRules), incomplete

    var exists: Bool { self != .off }
    var rules: PowerRules? {
        if case .installed(let saved) = self { return saved }
        return nil
    }

    static func current() -> PowerAutomation {
        let dir = "/private/var/db/local.shiftcontrol.intel.switch"
        let job = "/Library/LaunchDaemons/local.shiftcontrol.intel.switch.plist"
        let helper = "/Library/PrivilegedHelperTools/local.shiftcontrol.intel.switch"
        var missing = 0
        for path in [dir,job,helper] {
            var info = stat()
            guard lstat(path,&info) == 0 else {
                guard errno == ENOENT else { return .incomplete }
                missing += 1
                continue
            }
            guard trusted(info,directory:path == dir) else { return .incomplete }
        }
        if missing == 3 { return .off }
        guard missing == 0, access(helper,X_OK) == 0 else { return .incomplete }

        let fd = open(dir+"/rules",O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return .incomplete }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd,&info) == 0, trusted(info,directory:false), (12...16).contains(info.st_size) else {
            return .incomplete
        }
        var bytes = [UInt8](repeating:0,count:17)
        let count = read(fd,&bytes,bytes.count)
        guard count == info.st_size, let text = String(bytes:bytes.prefix(count),encoding:.ascii),
              let saved = PowerRules.parse(text) else { return .incomplete }
        return .installed(saved)
    }

    fileprivate static func trusted(_ info:stat, directory:Bool) -> Bool {
        guard info.st_uid == 0, info.st_mode & 0o022 == 0 else { return false }
        let type = info.st_mode & S_IFMT
        return directory ? type == S_IFDIR : type == S_IFREG && info.st_nlink == 1
    }
}

struct SwitchReport: Equatable {
    let boot: String
    let supply: Supply
    let kind: PresetKind
    let value: Int
    let revision: Int
    // A verification after wake may produce exactly the same SS1 bytes.
    // Use the time from the open file descriptor to distinguish those reports.
    let modifiedAt:TimeInterval
    let manual:Bool

    static var lastWake:TimeInterval? {
        var value=timeval()
        var size=MemoryLayout.size(ofValue:value)
        guard sysctlbyname("kern.waketime",&value,&size,nil,0)==0,
              size==MemoryLayout.size(ofValue:value),value.tv_sec>0 else {return nil}
        return Double(value.tv_sec)+Double(value.tv_usec)/1_000_000
    }

    enum Verification {case beforeWake, failed, pending, manual, expired, verified}
    // Allow two one-minute verification intervals plus some scheduling jitter.
    static let maxAge:TimeInterval=135
    func verification(since wake:TimeInterval?, currentRevision:Int?, now:TimeInterval) -> Verification {
        if let wake,modifiedAt<wake {return .beforeWake}
        if revision==0 {return .failed}
        guard revision==currentRevision else {return .pending}
        // A manual marker only records an exception to automatic switching.
        // It never supplies the EPP itself and does not have a heartbeat.
        if manual {return .manual}
        guard modifiedAt<=now+1, now-modifiedAt<=Self.maxAge else {return .expired}
        return .verified
    }

    static func parse(_ line:String, rules:PowerRules, session:String?, modifiedAt:TimeInterval=0, includeManual:Bool=false) -> SwitchReport? {
        let fields=line.split(whereSeparator:{ $0.isWhitespace })
        let manual=includeManual && fields.first=="SM1"
        guard fields.count==6, (manual || fields[0]=="SS1"), let session, fields[1]==session,
              UUID(uuidString:session) != nil, fields[2]=="1" || fields[2]=="2",
              let revision=Int(fields[5]), (0...Int(Int32.max)).contains(revision) else {return nil}
        let source: Supply = fields[2]=="1" ? .battery : .adapter
        guard let kind=rules.assignments[source],let value=rules.value(for:source), (!manual || revision>0),
              line=="\(fields[0]) \(session) \(fields[2]) \(kind.powerCode) \(value) \(revision)\n" else {return nil}
        return SwitchReport(boot:session,supply:source,kind:kind,value:value,revision:revision,modifiedAt:modifiedAt,manual:manual)
    }
    static func current(rules:PowerRules,session:String?) -> SwitchReport? {
        let path="/private/var/db/local.shiftcontrol.intel.switch/status"
        let fd=open(path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        var info=stat()
        guard fstat(fd,&info)==0,PowerAutomation.trusted(info,directory:false),
              info.st_size>0, info.st_size<96 else {return nil}
        var buffer=[UInt8](repeating:0,count:96)
        let n=read(fd,&buffer,buffer.count)
        guard n==info.st_size,let line=String(bytes:buffer.prefix(n),encoding:.ascii) else {return nil}
        let modifiedAt=Double(info.st_mtimespec.tv_sec)+Double(info.st_mtimespec.tv_nsec)/1_000_000_000
        return parse(line,rules:rules,session:session,modifiedAt:modifiedAt,includeManual:true)
    }
}
