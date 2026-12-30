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
        source = reference == nil ? nil : FrequencySource()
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
        guard fields.count == 2, let id = Int(fields[1]), id >= 0 else { return }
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

private final class FrequencySource {
    private let channels: CFMutableDictionary
    private let subscription: CFTypeRef

    init?() {
        // Prefer the narrow subgroup. Some drivers may expose a group without it.
        func channelsIn(_ subgroup: CFString?) -> CFDictionary? {
            guard let available = copyGroup("pmtelemetry_cpu" as CFString, subgroup, 0, 0, 0)?.takeRetainedValue(),
                  let rows = (available as NSDictionary)["IOReportChannels"] as? [NSDictionary],
                  !rows.isEmpty else { return nil }
            return available
        }
        guard let available = channelsIn("msr" as CFString) ?? channelsIn(nil),
              let selected = CFDictionaryCreateMutableCopy(nil, 0, available) else { return nil }
        var accepted: Unmanaged<CFMutableDictionary>?
        defer { accepted?.release() }
        guard let sub = subscribe(nil, selected, &accepted, 0, nil)?.takeRetainedValue() else { return nil }
        channels = selected
        subscription = sub
    }

    func snapshot() -> FrequencyCounters? {
        guard let data = sample(subscription, channels, nil)?.takeRetainedValue(),
              let rows = (data as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return nil }
        var result = FrequencyCounters()
        for row in rows {
            let channel = row as CFDictionary
            guard let name = channelName(channel)?.takeUnretainedValue() as String? else { continue }
            result.record(name, channelInteger(channel, 0))
        }
        return result
    }
}

// Read-only libIOReport API. Create/Copy returns retained objects, Get borrows.
@_silgen_name("IOReportCopyChannelsInGroup")
private func copyGroup(_ group: CFString, _ subgroup: CFString?, _ a: UInt64, _ b: UInt64, _ c: UInt64) -> Unmanaged<CFDictionary>?
@_silgen_name("IOReportCreateSubscription")
private func subscribe(_ allocator: CFAllocator?, _ channels: CFMutableDictionary, _ accepted: UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, _ flags: UInt64, _ context: CFTypeRef?) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOReportCreateSamples")
private func sample(_ subscription: CFTypeRef, _ channels: CFMutableDictionary, _ context: CFTypeRef?) -> Unmanaged<CFDictionary>?
@_silgen_name("IOReportChannelGetChannelName")
private func channelName(_ channel: CFDictionary) -> Unmanaged<CFString>?
@_silgen_name("IOReportSimpleGetIntegerValue")
private func channelInteger(_ channel: CFDictionary, _ index: Int32) -> Int64
