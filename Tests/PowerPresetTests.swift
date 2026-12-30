import Foundation

@main struct PowerPresetTests {
    static func main() {
        var assignments = PowerAssignments()
        precondition(!assignments.enabled)
        let off = assignments.rules(using:.defaults)
        precondition(off.arguments == ["0","0","0","0"] && off.value(for:.battery) == nil)
        precondition(!PowerAutomation.off.exists && PowerAutomation.off.rules == nil)
        precondition(PowerAutomation.incomplete.exists && PowerAutomation.incomplete.rules == nil)

        assignments[.battery] = .efficiency
        assignments[.adapter] = .performance
        precondition(assignments == PowerAssignments(battery:.efficiency,adapter:.performance))
        let custom = EPPPresets(performance:"32",balanced:"147",efficiency:"210")!
        let rules = assignments.rules(using:custom)
        precondition(rules.arguments == ["3","210","1","32"])
        precondition(PowerRules.parse("SW1 3 210 1 32\n") == rules)
        let session="64B1CE16-86FF-4996-A044-73CA03F378A1"
        let status="SS1 \(session) 1 3 210 22\n"
        let report=SwitchReport.parse(status,rules:rules,session:session)
        precondition(report?.value==210 && report?.revision==22 && report?.supply == .battery)
        precondition(SwitchReport.parse(status,rules:rules,session:UUID().uuidString)==nil)
        precondition(SwitchReport.parse("SS1 \(session) 2 1 32 0\n",rules:rules,session:session)?.revision==0)
        // A post-wake readback can reconfirm all eight values without a CPU
        // write. Identical status text must still be processed a second time.
        let before=SwitchReport.parse(status,rules:rules,session:session,modifiedAt:99)!
        let after=SwitchReport.parse(status,rules:rules,session:session,modifiedAt:101)!
        precondition(before != after)
        precondition(before.verification(since:100,currentRevision:22,now:102) == .beforeWake)
        precondition(after.verification(since:100,currentRevision:nil,now:102) == .pending)
        precondition(after.verification(since:100,currentRevision:23,now:102) == .pending)
        precondition(after.verification(since:100,currentRevision:22,now:102) == .verified)
        precondition(before.verification(since:nil,currentRevision:22,now:102) == .verified)
        let failed=SwitchReport.parse("SS1 \(session) 2 1 32 0\n",rules:rules,session:session,modifiedAt:102)!
        precondition(failed.verification(since:100,currentRevision:22,now:102) == .failed)
        precondition(SwitchReport.parse("SM1 \(session) 2 1 32 22\n",rules:rules,session:session)==nil)
        precondition(after.verification(since:nil,currentRevision:22,now:236) == .verified)
        precondition(after.verification(since:nil,currentRevision:22,now:237) == .expired)
        precondition(after.verification(since:nil,currentRevision:22,now:99) == .expired)
        let override=SwitchReport.parse("SM1 \(session) 2 1 32 22\n",rules:rules,session:session,modifiedAt:101,includeManual:true)!
        precondition(override.verification(since:nil,currentRevision:22,now:500) == .manual)
        precondition(override.verification(since:nil,currentRevision:23,now:500) == .pending)
        // The helper deliberately retains SM1 across wake or an override.
        // It still has to match this boot, assignment and positive revision.
        precondition(override.verification(since:200,currentRevision:22,now:500) == .manual)
        precondition(override.verification(since:200,currentRevision:23,now:500) == .pending)
        precondition(override.verification(since:200,currentRevision:nil,now:500) == .pending)
        precondition(after.verification(since:200,currentRevision:22,now:500) == .beforeWake)
        precondition(SwitchReport.parse("SM1 \(session) 2 1 32 22\n",rules:rules,session:UUID().uuidString,includeManual:true)==nil)
        precondition(SwitchReport.parse("SM1 \(session) 1 1 32 22\n",rules:rules,session:session,includeManual:true)==nil)
        precondition(SwitchReport.parse("SM1 \(session) 2 1 33 22\n",rules:rules,session:session,includeManual:true)==nil)
        precondition(SwitchReport.parse("SM1 \(session) 2 1 32 0\n",rules:rules,session:session,includeManual:true)==nil)
        let live=Reading(levels:Array(repeating:210,count:8),revision:22)
        precondition(rules.menuStatus(for:.adapter,verified:nil)=="Auto target 32 · Unverified")
        precondition(rules.menuStatus(for:.adapter,verified:live)=="Auto target 32 · Verified 210")
        precondition(rules.menuStatus(for:.battery,verified:live)=="Auto · Efficiency · EPP 210")
        precondition(off.menuStatus(for:.battery,verified:live)=="Auto · Keep current")
        for bad in ["","SS1 \(session) 1 1 210 22\n","SS1 \(session) 2 1 31 22\n",
                    "SS1 \(session) 2 1 32 -1\n",status+"\n"] {
            precondition(SwitchReport.parse(bad,rules:rules,session:session)==nil)
        }
        precondition(PowerAutomation.installed(rules).exists && PowerAutomation.installed(rules).rules == rules)
        precondition(assignments.rules(using:EPPPresets(performance:"32",balanced:"111",efficiency:"210")!) == rules)
        precondition(assignments.rules(using:EPPPresets(performance:"31",balanced:"147",efficiency:"210")!) != rules)
        assignments[.battery] = nil
        precondition(assignments.enabled && assignments.rules(using:.defaults).arguments == ["0","0","1","0"])
        precondition(PowerRules.parse("SW1 0 0 1 0\n")?.value(for:.adapter) == 0)
        precondition(PowerRules.parse("SW1 2 128 0 0\n")?.assignments == PowerAssignments(battery:.balanced))

        let choices: [PresetKind?] = [nil,.performance,.balanced,.efficiency]
        for n in 0...255 {
            let presets = EPPPresets(performance:String(n),balanced:String((n+1)%256),efficiency:String((n+2)%256))!
            for battery in choices {
                for adapter in choices {
                    let assignments = PowerAssignments(battery:battery,adapter:adapter)
                    let saved = assignments.rules(using:presets)
                    let parsed = PowerRules.parse("SW1 "+saved.arguments.joined(separator:" ")+"\n")
                    precondition(parsed == (assignments.enabled ? saved : nil))
                    precondition(saved.value(for:.battery) == battery.map { presets[$0] })
                    precondition(saved.value(for:.adapter) == adapter.map { presets[$0] })
                }
            }
        }
        precondition(PowerRules.parse("SW1 2 255 2 255\n") != nil)
        precondition(PowerRules.parse("SW1 2 255 1 255\n") != nil)
        for bad in ["", "SW1", "SW1 0 0 0 0\n", "SW1 3 4 3 5\n", "SW1 4 0 2 3\n", "SW1 1 4 4 0\n",
                    "SW1 0 1 1 2\n", "SW1 2 3 0 1\n", "SW1 2 256 0 0\n", "SW1 1 0 2 -1\n", "SW1 2 2 1 256\n",
                    "SW2 2 3 1 1\n", "SW1 2 3 1 2", "SW1 2 3 1 2\n\n", "SW1 2 3 1 2\r\n", "SW1 2 3 1 2\0\n",
                    "SW1 2 3 1 2 3\n", "SW1 2  3 1 2\n", "SW1 02 3 1 2\n", "SW1 2 03 1 2\n", "SW1 2 ３ 1 2\n"] {
            precondition(PowerRules.parse(bad) == nil,"Unexpected rule accepted: "+bad)
        }
        print("Passed power preset assignments, 4,096 combinations, disabled slots, edited values, malformed records, wake freshness, manual exceptions and menu status.")
    }
}
