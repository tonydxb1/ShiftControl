import Foundation
import Darwin

// Ventura on Intel. The CPU publishes per-thread APERF / MPERF counters through
// Apple's pmtelemetry driver. Use only a read-only IOReport subscription.
// Counter discovery: https://github.com/exelban/stats/issues/3782
final class IntelFrequency {
    private let source: FrequencySource?
    private var previous: [CounterPair]?
    private var lastTime: TimeInterval?
    private let reference: Double?
    private let count: Int

    init() {
        count = ProcessInfo.processInfo.activeProcessorCount
        reference = Self.referenceGHz()
        source = reference == nil ? nil : FrequencySource()
    }

    /// The active-time weighted mean over the elapsed interval. Call on one queue.
    /// The first sample seeds the counters. Missing data, sleep and resets return nil.
    func readGHz() -> Double? {
        let now = ProcessInfo.processInfo.systemUptime
        guard let reference, let current = source?.snapshot(count: count) else {
            previous = nil
            lastTime = nil
            return nil
        }
        defer {
            previous = current
            lastTime = now
        }
        guard let previous, let lastTime, (0.05...10).contains(now-lastTime) else { return nil }
        var actual = 0.0, nominal = 0.0
        for (old, new) in zip(previous, current) {
            guard new.a >= old.a, new.m >= old.m else { return nil }
            let elapsed = new.m-old.m
            if elapsed > 0 {
                actual += Double(new.a-old.a)
                nominal += Double(elapsed)
            }
        }
        guard actual > 0, nominal > 0 else { return nil }
        let ghz = reference * actual / nominal
        return (0.05...6.0).contains(ghz) ? ghz : nil
    }

    private static func referenceGHz() -> Double? {
        var hz: UInt64 = 0
        var len = MemoryLayout.size(ofValue: hz)
        guard sysctlbyname("machdep.tsc.frequency",&hz,&len,nil,0) == 0,
              len == 8, hz > 0 else { return nil }
        return Double(hz)/1e9
    }
}

private struct CounterPair {
    var a: Int64 = -1
    var m: Int64 = -1
}

private final class FrequencySource {
    private let channels: CFMutableDictionary
    private let subscription: CFTypeRef

    init?() {
        guard let available = copyGroup("pmtelemetry_cpu" as CFString, "msr" as CFString, 0, 0, 0)?.takeRetainedValue(),
              let selected = CFDictionaryCreateMutableCopy(nil, 0, available) else { return nil }
        var accepted: Unmanaged<CFMutableDictionary>?
        defer { accepted?.release() }
        guard let sub = subscribe(nil, selected, &accepted, 0, nil)?.takeRetainedValue() else { return nil }
        channels = selected
        subscription = sub
    }

    func snapshot(count: Int) -> [CounterPair]? {
        guard count > 0,
              let data = sample(subscription, channels, nil)?.takeRetainedValue(),
              let rows = (data as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return nil }
        var result = [CounterPair](repeating: CounterPair(),count: count)
        for row in rows {
            let channel = row as CFDictionary
            guard let name = channelName(channel)?.takeUnretainedValue() as String? else { continue }
            let acnt = name.hasPrefix("MSR_IA32_ACNT ")
            guard acnt || name.hasPrefix("MSR_IA32_MCNT "),
                  let idx = Int(name.dropFirst(14)), result.indices.contains(idx) else { continue }
            let counter = channelInteger(channel, 0)
            if acnt { result[idx].a = counter } else { result[idx].m = counter }
        }
        return result.allSatisfy { $0.a >= 0 && $0.m >= 0 } ? result : nil
    }
}

// Read-only libIOReport API. Create/Copy returns retained objects, Get borrows.
@_silgen_name("IOReportCopyChannelsInGroup")
private func copyGroup(_ group: CFString, _ subgroup: CFString, _ a: UInt64, _ b: UInt64, _ c: UInt64) -> Unmanaged<CFDictionary>?
@_silgen_name("IOReportCreateSubscription")
private func subscribe(_ allocator: CFAllocator?, _ channels: CFMutableDictionary, _ accepted: UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, _ flags: UInt64, _ context: CFTypeRef?) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOReportCreateSamples")
private func sample(_ subscription: CFTypeRef, _ channels: CFMutableDictionary, _ context: CFTypeRef?) -> Unmanaged<CFDictionary>?
@_silgen_name("IOReportChannelGetChannelName")
private func channelName(_ channel: CFDictionary) -> Unmanaged<CFString>?
@_silgen_name("IOReportSimpleGetIntegerValue")
private func channelInteger(_ channel: CFDictionary, _ index: Int32) -> Int64
