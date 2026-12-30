import Foundation
@main struct HistoryTests {
    static func temperatures() {
        precondition(CPUTemperature.decode(high:86,low:188)==86.734375)
        precondition(CPUTemperature.decode(high:0,low:0)==nil)
        precondition(CPUTemperature.decode(high:255,low:128)==nil)
        precondition(CPUTemperature.decode(high:127,low:255)==nil)

        func info(_ length: UInt8, _ type: String) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 80)
            bytes[28] = length
            bytes.replaceSubrange(32..<36, with: type.utf8.reversed())
            return bytes
        }
        typealias Format = CPUTemperature.Format
        var packet = info(2, "sp78")
        packet[48] = 67
        packet[49] = 128
        precondition(Format(info: packet)?.decode(packet) == 67.5)
        packet[29] = 1
        precondition(Format(info: packet) == nil)
        precondition(Format(info: []) == nil && Format.sp78.decode([]) == nil)
        precondition(Format(info: info(2,"flt ")) == nil && Format(info: info(4,"sp78")) == nil)
        precondition(Format(info: info(2,"ui16")) == nil)
        packet = info(4, "flt ")
        packet.replaceSubrange(48..<52, with: [0,0,0x71,0x42])
        precondition(Format(info: packet)?.decode(packet) == 60.25)
        precondition(Format(info: info(4,"flt\0")) == .flt)
        packet.replaceSubrange(48..<52, with: [0,0,0xc0,0x7f]) // NaN
        precondition(Format.flt.decode(packet) == nil)

        var values: [String:Double] = ["TC0P":50, "TC0H":70, "TCGC":75, "TC0F":88]
        func selected() -> (keys:[String], value:Double)? { CPUTemperature.discover { values[$0] } }
        precondition(selected() == nil)
        values["TC1C"] = 65
        values["TC8c"] = 87
        precondition(selected()?.keys == ["TC1C","TC8c"] && selected()?.value == 87)
        values["TC0E"] = 70
        precondition(selected()?.value == 70)
        values["TC0D"] = 75
        precondition(selected()?.value == 75)
        values["TCXC"] = 80
        precondition(selected()?.keys == ["TCXC"] && selected()?.value == 80)
    }

    static func frequency() {
        func sample(_ a: Int64, _ m: Int64, _ id: Int = 0) -> FrequencyCounters {
            var data = FrequencyCounters()
            data.record("MSR_IA32_MCNT \(id)",m)
            data.record("MSR_IA32_ACNT \(id)",a)
            return data
        }
        var invalid = FrequencyCounters()
        invalid.record("MSR_IA32_ACNT 0",50)
        invalid.record("MSR_IA32_MCNT 1",100)
        invalid.record("MSR_IA32_MCNT 0",-1)
        invalid.record("MSR_IA32_MCNT 0 extra",40)
        invalid.record("MSR_IA32_MCNT -1",50)
        invalid.record("not_a_counter 0",80)
        precondition(invalid.pairs == nil)
        invalid.record("MSR_IA32_MCNT 0",100)
        precondition(invalid.pairs?.count == 1)
        invalid.record("MSR_IA32_MCNT 0",101)
        precondition(invalid.pairs == nil)

        var requests=[String]()
        let partial=FrequencyDiscovery.select({ group -> Int? in
            requests.append(group ?? "full")
            return requests.count
        },sample:{ $0 == 1 ? invalid : sample(100,50) })
        precondition(partial==2 && requests==["msr","full"])
        requests.removeAll()
        let narrow=FrequencyDiscovery.select({ group -> Int? in
            requests.append(group ?? "full")
            return requests.count
        },sample:{ _ in sample(0,0) })
        precondition(narrow==1 && requests==["msr"])
        let missing=FrequencyDiscovery.select({ _ -> Int? in nil },sample:{_ in preconditionFailure("Missing source sampled")})
        precondition(missing==nil)
        let incomplete=FrequencyDiscovery.select({ _ in 1 },sample:{ _ in invalid })
        precondition(incomplete==nil)
        precondition(IOReportAPI(lookup:{_ in nil})==nil)
        // The resolver must reject a partially available API before making
        // even one call. Addresses returned by this stub are never invoked.
        let symbols=["IOReportCopyChannelsInGroup","IOReportCreateSubscription","IOReportCreateSamples",
                     "IOReportChannelGetChannelName","IOReportSimpleGetIntegerValue"]
        for omitted in symbols {
            var lookedUp=[String]()
            let result=IOReportAPI { name in
                lookedUp.append(name)
                return name==omitted ? nil : UnsafeMutableRawPointer(bitPattern:1)
            }
            precondition(result==nil && lookedUp.last==omitted)
        }

        var window = FrequencyWindow()
        var old = sample(10,20,2)
        old.record("MSR_IA32_MPERF  15",150)
        old.record("MSR_IA32_APERF  15",200)
        var new = sample(210,120,2)
        new.record("MSR_IA32_APERF 15",500)
        new.record("MSR_IA32_MPERF 15",450)
        precondition(window.read(old, at: 1, reference: 2) == nil)
        precondition(window.threadCount == 2)
        // Weighted mean = 2 * (200 + 300) / (100 + 300), not mean of ratios.
        precondition(window.read(new, at: 2, reference: 2) == 2.5)
        precondition(window.read(new, at: 3, reference: 2) == nil) // idle
        precondition(window.read(sample(30,40), at: 4, reference: 2) == nil) // threads changed
        precondition(window.read(sample(60,60), at: 5, reference: 2) == 3)
        precondition(window.read(sample(0,0), at: 6, reference: 2) == nil) // reset
        precondition(window.read(sample(1,1), at: 20, reference: 2) == nil) // long gap
        precondition(window.read(nil, at: 21, reference: 2) == nil)
        precondition(window.read(sample(10,10), at: 22, reference: 2) == nil)
        precondition(window.read(sample(90,11), at: 23, reference: 2) == nil) // implausible
        precondition(window.read(sample(100,21), at: 24, reference: 2) == 2)
    }

    static func sensorRetry() {
        var attempts = 0
        var sensor = SensorReader({ attempts += 1; return attempts }) { $0 == 3 ? 65.0 : nil }
        for i in 1...32 { precondition(sensor.read(at: Double(i), reset: false) == nil) }
        precondition(attempts == 1)
        precondition(sensor.read(at: 33, reset: false) == nil && attempts == 2)
        precondition(sensor.read(at: 34, reset: true) == 65 && attempts == 3)
        precondition(sensor.read(at: 35, reset: false) == 65 && attempts == 3)
    }

    static func main() {
        temperatures()
        frequency()
        sensorRetry()
        func point(_ i:Int, _ f:Double?,_ t:Double?) -> Sample {Sample(time:Double(i),frequency:f,temperature:t)}
        var h=History()
        precondition(h.mean(.temperature)==nil)
        for i in 1...12 { h.add(point(i,2,70)) }
        h.mark("EPP 100",at:12.5)
        h.add(point(13,4.7,99)) // Sample spans the transition and must be excluded.
        h.add(point(14,3,80))
        precondition(h.comparison(.frequency)==nil)
        for i in 15...30 { h.add(point(i,3,80)) }
        let (oldF,newF)=h.comparison(.frequency)!
        let (oldT,newT)=h.comparison(.temperature)!
        precondition(oldF==2 && newF==3 && oldT==70 && newT==80)
        h.add(point(31,nil,nil))
        precondition(h.samples.last?.frequency==nil && h.samples.last?.temperature==nil)
        h.mark("Low Power on",at:31)
        precondition(h.comparison(.temperature)==nil)
        for i in 32...98 {h.add(point(i,1.5,65))}
        precondition(h.visibleEvents.isEmpty && h.samples.count==61 && h.span==60)
        precondition(h.mean(.frequency)==1.5 && h.mean(.temperature)==65)
        precondition(Metric.frequency.scale(h.samples).contains(1.5))
        precondition(Metric.temperature.scale(h.samples).contains(65))
        h.add(point(200,nil,61))
        precondition(h.samples.count==1 && h.mean(.frequency)==nil && h.span==10)
        print("Passed optional IOReport loading, fallback channel discovery, CPU sensor selection, decoding, counter pairing, frequency averaging, retry, history and gap tests.")
    }
}
