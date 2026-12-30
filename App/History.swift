import Foundation
import CoreFoundation

struct Sample {
    let time:TimeInterval
    let frequency:Double?
    let temperature:Double?
    var proximity=false
}

struct Event {
    let time: TimeInterval
    let title: String
}

enum Metric {
    case frequency, temperature
    var title:String { self == .frequency ? "CPU frequency" : "CPU temperature" }
    var unit:String { self == .frequency ? "GHz" : "°C" }
    func value(_ sample: Sample) -> Double? { self == .frequency ? sample.frequency : sample.temperature }
    func format(_ n:Double) -> String { String(format:self == .frequency ? "%.2f" : "%.1f", n) }
    // Both endpoints are labeled. Keep room above and below the signal.
    func scale(_ samples:[Sample]) -> ClosedRange<Double> {
        let values = samples.compactMap(value)
        let step:Double = self == .frequency ? 0.5 : 5
        let minValue=values.min() ?? 0
        let maxValue=values.max() ?? step*2
        let lo=max(0, floor(minValue/step - 0.25)*step)
        let hi=max(lo+2*step,ceil(maxValue/step + 0.25)*step)
        return lo...hi
    }
    func tick(_ value:Double) -> String {
        String(format:self == .frequency ? "%.1f" : "%.0f",value)
    }
}
struct History {
    private(set) var samples=[Sample]()
    private(set) var events=[Event]()
    private(set) var proximity=false
    private(set) var now:TimeInterval=0
    var span:TimeInterval {
        guard let start=samples.first?.time else { return 10 }
        return max(10,min(60,ceil((now-start)/5)*5))
    }
    var visibleEvents:[Event] { events.filter { now-$0.time <= span } }
    mutating func add(_ sample:Sample) {
        if let prior=samples.last, sample.time<=prior.time { return }
        if let prior=samples.last, sample.time-prior.time>5 {
            samples.removeAll()
            events.removeAll { $0.time < sample.time-1 }
        }
        if sample.temperature != nil && sample.proximity != proximity {
            // Comparing a nearby sensor against the die would show a false
            // temperature change. Keep the CPU speed trace and event times.
            samples=samples.map { Sample(time:$0.time,frequency:$0.frequency,temperature:nil) }
            proximity=sample.proximity
        }
        samples.append(sample)
        now=max(now,sample.time)
        samples.removeAll { now-$0.time>60 }
        events.removeAll { now-$0.time>60 }
    }
    mutating func mark(_ title:String,at time:TimeInterval=Date.timeIntervalSinceReferenceDate) {
        events.append(Event(time:time,title:title))
        now=max(now,time)
    }
    func mean(_ metric:Metric) -> Double? {
        let numbers=samples.compactMap(metric.value)
        return numbers.isEmpty ? nil : numbers.reduce(0,+)/Double(numbers.count)
    }
    // Compare up to ten complete samples on either side of the most recent event.
    // Avoid crossing the previous event or including the interval that straddled the change.
    func comparison(_ metric:Metric) -> (Double,Double)? {
        guard let event=visibleEvents.last else { return nil }
        let minimum=max(event.time-10,(events.dropLast().last?.time ?? -Double.infinity)+1)
        let prior=samples.filter { $0.time>=minimum && $0.time<event.time }.compactMap(metric.value)
        let following=samples.filter { $0.time>=event.time+1 && $0.time<event.time+11 }.compactMap(metric.value)
        guard prior.count>=3,following.count>=3 else { return nil }
        return (prior.reduce(0,+)/Double(prior.count),following.reduce(0,+)/Double(following.count))
    }
}

// A missing driver or sensor should not force the other driver to reconnect
// or trigger an SMC key scan every second. Retry sooner after a wake or gap.
struct SensorReader<Source> {
    private let make: () -> Source
    private let sample: (Source) -> Double?
    private(set) var source: Source?
    private var failures = 0
    private var retryAt: TimeInterval = 0

    init(_ make: @escaping () -> Source, sample: @escaping (Source) -> Double?) {
        self.make = make
        self.sample = sample
    }

    mutating func read(at time: TimeInterval, reset: Bool) -> Double? {
        if reset {
            source = nil
            failures = 0
            retryAt = 0
        }
        guard time >= retryAt else { return nil }
        if source == nil { source = make() }
        let value = source.flatMap(sample)
        failures = value == nil ? failures + 1 : 0
        if failures >= 3 {
            source = nil
            failures = 0
            retryAt = time + 30
        }
        return value
    }
}

final class LiveMonitor {
    private let queue=DispatchQueue(label:"local.shiftcontrol.sensors",qos:.utility)
    private var frequency = SensorReader(IntelFrequency.init) { $0.readGHz() }
    private var temperature = SensorReader(CPUTemperature.init) { $0.read() }
    private var previous:TimeInterval=0
    private var pending=false

    // Called on the main queue. A slow sensor cannot queue a backlog or block editing.
    func poll(_ completion:@escaping (Sample)->Void) {
        guard !pending else {return}
        pending=true
        queue.async {
            let time=Date.timeIntervalSinceReferenceDate
            let reset = time-self.previous>5 || time<self.previous
            self.previous=time
            let clock = self.frequency.read(at: time, reset: reset)
            let temp = self.temperature.read(at: time, reset: reset)
            let sample=Sample(time:time,frequency:clock,temperature:temp,
                              proximity:self.temperature.source?.isProximity ?? false)
            // NSMenu tracks pointer events in a nested run loop. Deliver on
            // common modes so the visible menu can update during tracking.
            CFRunLoopPerformBlock(CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue) {
                self.pending=false
                completion(sample)
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }
}
