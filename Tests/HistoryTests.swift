import Foundation
@main struct HistoryTests {
    static func main() {
        precondition(CPUTemperature.decode(high:86,low:188)==86.734375)
        precondition(CPUTemperature.decode(high:0,low:0)==nil)
        precondition(CPUTemperature.decode(high:255,low:128)==nil)
        precondition(CPUTemperature.decode(high:127,low:255)==nil)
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
        print("Passed sensor decoding, missing samples, comparison averages, history expiry and gap handling.")
    }
}
