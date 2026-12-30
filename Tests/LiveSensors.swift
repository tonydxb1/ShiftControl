import Foundation
import Darwin
@main struct LiveSensors {
    static func main() {
        let clock=IntelFrequency()
        let temp=CPUTemperature()
        let limit=Int(CommandLine.arguments.dropFirst().first ?? "10") ?? 10
        _=clock.readGHz()
        var valid=0
        for i in 1...limit {
            usleep(1000000)
            let f=clock.readGHz(), t=temp.read()
            var lpm:Int32 = -1
            var size=4
            sysctlbyname("machdep.xcpm.lpm_enabled",&lpm,&size,nil,0)
            if let f, let t {
                print(String(format:"%2d   %5.3f GHz   %4.1f °C   Low power %d",i,f,t,lpm))
                valid+=1
            } else { print("Sensor unavailable") }
            fflush(stdout)
        }
        exit(valid>0 ? 0:1)
    }
}
