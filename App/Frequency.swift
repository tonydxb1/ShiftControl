import Foundation
import Darwin

// Apple's pmtelemetry driver can publish per-thread APERF / MPERF counters.
// Use only a read-only IOReport subscription.
// Counter discovery: https://github.com/exelban/stats/issues/3782
final class IntelFrequency {
    private let source: FrequencySource?
    private let reference: Double?
    private var window = FrequencyWindow()
    var threadCount: Int { window.threadCount }

    init() {
        reference = Self.referenceGHz()
        source = reference == nil ? nil : FrequencySource.discover()
    }

    /// The active-time weighted mean over the elapsed interval. Call on one queue.
    func readGHz() -> Double? {
        guard let reference else { return nil }
        return window.read(source?.snapshot(), at: ProcessInfo.processInfo.systemUptime, reference: reference)
    }

    private static func referenceGHz() -> Double? {
        // This is a conversion factor. A base clock or CPU ceiling cannot
        // supply a live reading when the reference or counters are missing.
        var hz: UInt64 = 0
        var len = MemoryLayout.size(ofValue: hz)
        guard sysctlbyname("machdep.tsc.frequency",&hz,&len,nil,0) == 0,
              len == 8, hz > 0 else { return nil }
        return Double(hz)/1e9
    }
}

// Thread IDs in IOReport need not be contiguous or match the number of
// processors the scheduler currently considers active. Pair only by ID.
struct FrequencyCounters {
    struct Pair {
        var actual: Int64 = -1
        var nominal: Int64 = -1
    }
    private var threads = [Int:Pair]()
    private var ambiguous = false

    mutating func record(_ name: String, _ value: @autoclosure () -> Int64) {
        let fields = name.split(whereSeparator: { $0.isWhitespace })
        // Int("+0") and Int("-0") both alias the real thread 0.
        guard fields.count == 2, fields[1].utf8.allSatisfy({ (48...57).contains($0) }),
              let id = Int(fields[1]) else { return }
        let field: WritableKeyPath<Pair,Int64>
        switch fields[0] {
        case "MSR_IA32_ACNT", "MSR_IA32_APERF": field = \.actual
        case "MSR_IA32_MCNT", "MSR_IA32_MPERF": field = \.nominal
        default: return
        }
        let count = value()
        guard count >= 0 else { return }
        var pair = threads[id] ?? Pair()
        if pair[keyPath: field] >= 0 && pair[keyPath: field] != count { ambiguous = true }
        pair[keyPath: field] = count
        threads[id] = pair
    }

    var pairs: [Int:Pair]? {
        guard !ambiguous else { return nil }
        let complete = threads.filter { $0.value.actual >= 0 && $0.value.nominal >= 0 }
        return complete.isEmpty ? nil : complete
    }
}

struct FrequencyWindow {
    private var previous: [Int:FrequencyCounters.Pair]?
    private var lastTime: TimeInterval?
    var threadCount: Int { previous?.count ?? 0 }

    /// The first reading and each change of reporting threads seed a new interval.
    mutating func read(_ snapshot: FrequencyCounters?, at now: TimeInterval, reference: Double) -> Double? {
        let current = snapshot?.pairs
        defer {
            previous = current
            lastTime = now
        }
        guard let previous, let current, previous.keys == current.keys,
              let lastTime, (0.05...10).contains(now-lastTime) else { return nil }
        var actual = 0.0, nominal = 0.0
        for (id,new) in current {
            guard let old = previous[id],
                  new.actual >= old.actual, new.nominal >= old.nominal else { return nil }
            let elapsed = new.nominal-old.nominal
            if elapsed > 0 {
                actual += Double(new.actual-old.actual)
                nominal += Double(elapsed)
            }
        }
        guard actual > 0, nominal > 0 else { return nil }
        let ghz = reference * actual / nominal
        return (0.05...6.0).contains(ghz) ? ghz : nil
    }
}

// A private framework may be absent, or export only some of these functions.
// Resolve the complete set from the system image before making any calls.
// Keep the library loaded while subscriptions and their CF objects can exist.
struct IOReportAPI {
    typealias CopyGroup = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    typealias Subscribe = @convention(c) (CFAllocator?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> Unmanaged<CFTypeRef>?
    typealias Sample = @convention(c) (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    typealias ChannelName = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    typealias Integer = @convention(c) (CFDictionary, Int32) -> Int64

    let copyGroup: CopyGroup
    let subscribe: Subscribe
    let sample: Sample
    let channelName: ChannelName
    let integer: Integer

    static let shared: IOReportAPI? = {
        guard let library=dlopen("/usr/lib/libIOReport.dylib",RTLD_LOCAL | RTLD_LAZY) else {return nil}
        let result=IOReportAPI { dlsym(library,$0) }
        if result == nil { dlclose(library) }
        return result
    }()

    init?(lookup:(String) -> UnsafeMutableRawPointer?) {
        guard let group=lookup("IOReportCopyChannelsInGroup"),
              let subscription=lookup("IOReportCreateSubscription"),
              let data=lookup("IOReportCreateSamples"),
              let name=lookup("IOReportChannelGetChannelName"),
              let value=lookup("IOReportSimpleGetIntegerValue") else { return nil }
        copyGroup=unsafeBitCast(group,to:CopyGroup.self)
        subscribe=unsafeBitCast(subscription,to:Subscribe.self)
        sample=unsafeBitCast(data,to:Sample.self)
        channelName=unsafeBitCast(name,to:ChannelName.self)
        integer=unsafeBitCast(value,to:Integer.self)
    }
}

// Some OS builds expose the subgroup but omit its actual/reference counter
// pairs. A nonempty channel list alone does not establish a usable source.
enum FrequencyDiscovery {
    // The full CPU group can contain unrelated entries. A single unexpected
    // row must not discard all the usable thread counters in the group.
    static func rows(in data: CFDictionary) -> [NSDictionary] {
        guard let rows = (data as NSDictionary)["IOReportChannels"] as? [Any] else { return [] }
        return rows.compactMap { $0 as? NSDictionary }
    }

    static func select<Source>(_ open:(String?) -> Source?,
                               sample:(Source) -> FrequencyCounters?) -> Source? {
        for subgroup:String? in ["msr",nil] {
            if let source=open(subgroup), sample(source)?.pairs != nil {return source}
        }
        return nil
    }
}

private final class FrequencySource {
    private let api: IOReportAPI
    private let channels: CFMutableDictionary
    private let subscription: CFTypeRef

    static func discover() -> FrequencySource? {
        guard let api=IOReportAPI.shared else {return nil}
        return FrequencyDiscovery.select({ FrequencySource(api:api,subgroup:$0) },
                                         sample:{ $0.snapshot() })
    }

    private init?(api:IOReportAPI,subgroup:String?) {
        self.api=api
        guard let available=api.copyGroup("pmtelemetry_cpu" as CFString,subgroup as CFString?,0,0,0)?.takeRetainedValue(),
              !FrequencyDiscovery.rows(in: available).isEmpty,
              let selected=CFDictionaryCreateMutableCopy(nil,0,available) else {return nil}
        var accepted:Unmanaged<CFMutableDictionary>?
        defer { accepted?.release() }
        guard let sub=api.subscribe(nil,selected,&accepted,0,nil)?.takeRetainedValue() else {return nil}
        channels=selected
        subscription=sub
    }

    func snapshot() -> FrequencyCounters? {
        guard let data=api.sample(subscription,channels,nil)?.takeRetainedValue() else {return nil}
        var result=FrequencyCounters()
        for row in FrequencyDiscovery.rows(in: data) {
            let channel=row as CFDictionary
            guard let name=api.channelName(channel)?.takeUnretainedValue() as String? else {continue}
            result.record(name,api.integer(channel,0))
        }
        return result
    }
}
