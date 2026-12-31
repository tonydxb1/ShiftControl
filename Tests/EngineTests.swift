import Foundation
@main struct Tests {
    static func main() throws {
        for n in 0...255 {
            precondition(parseEPP(String(n))==n)
            let fields=Array(repeating:String(n),count:8).joined(separator:" ")
            let r=try Reading.decode("EPP \(fields) 10\n",for:.apply(n))
            precondition(r.isUniform && !r.isStock && r.value==n)
            precondition(Action.reapply(n).arguments==["reapply",String(n)])
            precondition((try? Reading.decode("EPP \(fields) 10",for:.reapply(n)))==r)
            precondition((try? Reading.decode("EPP \(fields) 10",for:.reapply((n+1)%256)))==nil)
            precondition((try? Reading.decode("EPP \(fields) 10",for:.apply((n+1)%256)))==nil)
        }
        for base in [128,144,146] {
            let profile=Reading(levels:[base,base,0,base,base,base,base,base],revision:5)
            precondition(profile.matchesFactory(base) && !profile.matchesFactory(nil))
            precondition(!profile.matchesFactory(base+1))
            precondition(!Reading(levels:Array(repeating:base,count:8),revision:5).matchesFactory(base))
        }
        let original=SystemInfo.support
        let masked=ControlSupport(factoryEPP:128,eppReason:"",lowPowerSupported:true,
                                  systemOverride:120,canInspectOverride:true)
        let tableText="TABLE 120 128 128 0 128 128 128 128 128 5"
        let table=try TableSnapshot.decode(tableText+"\n",expecting:120)
        precondition(table.levels==[128,128,0,128,128,128,128,128] && table.systemOverride==120)
        precondition(!masked.supported && masked.factoryEPP==nil && table.isCurrent(masked,revision:5))
        precondition(!table.isCurrent(original,revision:5) && !table.isCurrent(masked,revision:nil))
        precondition(!table.isCurrent(masked,revision:6) && (try? Reading.decode(tableText,for:.read))==nil)
        precondition(StartupRecord.parse("SC1 0C12BB29-1560-49F2-94C3-CA266037963F \(tableText)\n")==nil)
        for n in [0,119,255,256] {
            precondition((try? TableSnapshot.decode(tableText,expecting:n))==nil)
        }
        for bad in ["","TABLE 120","EPP 120 128 128 0 128 128 128 128 128 5",
                    tableText+" 5",tableText+"\n"+tableText,"TABLE 120 1 1 1 1 1 1 1 5",
                    "TABLE 120 1 1 1 1 1 1 1 1 2147483648","TABLE 120 1 1 1 1 1 1 1 1 0",
                    "TABLE 120 1 1 1 1 1 1 1 256 5","TABLE 120 1 1 1 1 1 1 -1 1 5",
                    "TABLE 120 1 1 1 1 1 1 01 1 5","TABLE 120 1 1 1 1 1 1 1 1 +5"] {
            precondition((try? TableSnapshot.decode(bad,expecting:120))==nil)
        }
        for n in 1...255 {
            let policy=ControlSupport(factoryEPP:nil,eppReason:"",lowPowerSupported:true,systemOverride:n)
            precondition(!policy.supported && policy.systemOverride==n && policy.lowPowerSupported)
            precondition(!policy.canInspectOverride && !table.isCurrent(policy,revision:5))
            precondition(policy.eppReason.contains("override of \(n)."))
        }
        for n in [-1,0,256] {
            let policy=ControlSupport(factoryEPP:nil,eppReason:"Unavailable",lowPowerSupported:false,systemOverride:n)
            precondition(policy.systemOverride==nil && !policy.supported && policy.eppReason=="Unavailable")
        }
        let absent=ControlSupport(factoryEPP:nil,eppReason:"Waiting for XCPM",lowPowerSupported:true)
        SystemInfo.publish(absent)
        precondition(!SystemInfo.supported && SystemInfo.lowPowerSupported && SystemInfo.eppReason==absent.eppReason)
        for base in [144,146,128] {
            SystemInfo.publish(ControlSupport(factoryEPP:base,eppReason:"",lowPowerSupported:false))
            precondition(SystemInfo.supported && !SystemInfo.lowPowerSupported)
            let fields=[base,base,0,base,base,base,base,base].map(String.init).joined(separator:" ")
            let response=try Reading.decode("EPP \(fields) 2",for:.restore)
            precondition(response.isStock && response.value==base)
            SystemInfo.publish(absent)
            precondition(!response.isStock && (try? Reading.decode("EPP \(fields) 2",for:.restore))==nil)
        }
        SystemInfo.publish(original)
        let stock="EPP 128 128 0 128 128 128 128 128 3"
        let r=try Reading.decode(stock,for:.restore)
        precondition(r.isStock && r.value==128 && !r.isUniform)
        precondition((try? Reading.decode(stock, for:.apply(128)))==nil)
        for bad in ["","256","-1","\n","+5"," 2","１２３","1.5","255;","999999","١٢٣"] {
            precondition(parseEPP(bad)==nil)
        }
        for bad in ["", "EPP 128",stock+" TESTED 129 RESTORED 128",stock+" 128","EPP 256 128 0 0 0 0 0 0 1"] {
            precondition((try? Reading.decode(bad,for:.read))==nil)
        }
        print("Passed Swift input and readback checks for all 256 values and malformed results.")
        let uuid="0C12BB29-1560-49F2-94C3-CA266037963F"
        let payload="SC1 \(uuid) \(stock)\n"
        let parsed=StartupRecord.parse(payload)!
        precondition(parsed.reading.isStock && parsed.confirmed(uuid,3))
        precondition(!parsed.confirmed(uuid,4) && !parsed.confirmed(nil,3))
        precondition(!parsed.confirmed(UUID().uuidString,3))
        for bad in ["","SC1 other \(stock)\n",payload+"0","SC1 \(uuid) EPP 256 0 0 0 0 0 0 0 1\n"] {
            precondition(StartupRecord.parse(bad)==nil)
        }
        for time:TimeInterval? in [nil,0,-1,99,102,Double.nan,Double.infinity] {
            let item=StartupRecord.parse(payload,modifiedAt:time)!
            precondition(!item.verifiedSinceWake(uuid,3,wake:100,now:100))
        }
        let current=StartupRecord.parse(payload,modifiedAt:100)!
        precondition(current.verifiedSinceWake(uuid,3,wake:100,now:101))
        precondition(current.verifiedSinceWake(uuid,3,wake:nil,now:101))
        precondition(!current.verifiedSinceWake(uuid,4,wake:100,now:101))
        precondition(!current.verifiedSinceWake(uuid,3,wake:100.01,now:101))
        precondition(!current.verifiedSinceWake(nil,3,wake:100,now:101))
        func accepts(_ start:TimeInterval, after boundary:TimeInterval?, revision:Int?=3,
                     mode:Int?=1, pcps:Int?=0, overrideValue:Int?=0) -> Bool {
            PolicyEvidence.acceptsReply(3,currentRevision:revision,mode:mode,pcps:pcps,overrideValue:overrideValue,
                                        requestedAt:start,since:boundary,now:120)
        }
        precondition(accepts(90,after:nil) && accepts(101,after:100))
        precondition(!accepts(99.9,after:100) && !accepts(101,after:100,revision:4))
        precondition(!accepts(101,after:100,mode:nil) && !accepts(101,after:100,pcps:1))
        precondition(!accepts(101,after:100,overrideValue:120) && !accepts(101,after:100,overrideValue:nil))
        print("Passed runtime control recovery, board defaults, wake timestamps, startup UUID and revision validation.")
        let normal=TurboStatus.current()
        let capped=TurboStatus.available(base:2300,peak:4800,disabled:true)
        precondition(normal.disabled==false && capped.disabled==true && TurboStatus.unavailable("Unknown").disabled==nil)
        precondition(normal.accepts("TURBO capped 2300 800\n",disabling:true))
        precondition(capped.accepts("TURBO normal 4800 800",disabling:false))
        for bad in ["","TURBO capped 2300","TURBO normal 2300 800","TURBO capped 4800 800",
                    "TURBO capped 2300 2300","TURBO capped 2300 0","TURBO capped 2300 -1",
                    "TURBO capped 2300 0800","TURBO capped 2300 899","TURBO capped 2300 800\nerror"] {
            precondition(!normal.accepts(bad,disabling:true))
        }
        #if TEST_TRANSPORT
        try Admin.setTurboDisabled(true,from:normal)
        try Admin.setTurboDisabled(false,from:capped)
        // Linked with an unprivileged script and a fake executable. No device I/O.
        precondition((try? Admin.inspectTable())==nil)
        SystemInfo.publish(masked)
        let inspected=try Admin.inspectTable()
        precondition(inspected==table)
        for action in [Action.read,.apply(37),.reapply(37),.restore] {
            precondition((try? Admin.execute(action))==nil)
        }
        do {
            _=try Admin.setStartup(true)
            preconditionFailure("An override cannot be saved for startup")
        } catch ControlError.failed { }
        SystemInfo.publish(original)
        precondition(SystemInfo.supported && SystemInfo.lowPowerSupported)
        try Admin.setSwitching(PowerAssignments(battery:.efficiency,adapter:.performance).rules(using:.defaults))
        try Admin.setSwitching(PowerAssignments(adapter:.balanced).rules(using:.defaults))
        try Admin.setSwitching(nil)
        let repaired=try Admin.repairSwitch()
        precondition(repaired.isUniform && repaired.value==185 && repaired.revision==7)
        let startup=try Admin.setStartup(true)
        precondition(startup?.value==185)
        let removed=try Admin.setStartup(false)
        precondition(removed==nil)
        let read = try Admin.execute(.read)
        let apply = try Admin.execute(.apply(37))
        let repeated = try Admin.execute(.reapply(37))
        precondition(repeated.isUniform && repeated.value==37 && repeated.revision>apply.revision)
        let restore = try Admin.execute(.restore)
        precondition(read.isStock && apply.value==37 && apply.isUniform && restore.isStock)
        try Admin.setPower(false,for:.battery)
        try Admin.setPower(true,for:.adapter)
        do {
            try Admin.setPower(true,for:.battery)
            preconditionFailure("Accepted an unverified power setting")
        } catch ControlError.failed { }
        print("Passed local staging, checksum, argument delivery and response parsing without elevation.")
        #endif
    }
}
