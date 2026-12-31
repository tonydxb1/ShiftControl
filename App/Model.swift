import SwiftUI
import Combine

final class Dashboard: ObservableObject {
    @Published private(set) var access=SystemInfo.support
    private var seenWake=SwitchReport.lastWake
    // macOS can temporarily take over EPP without changing the table revision.
    // Never resurrect an earlier boot/daemon confirmation when control returns.
    private var lastOverride:TimeInterval?
    private var evidenceSince:TimeInterval? {
        guard let lastOverride else {return seenWake}
        return max(lastOverride,seenWake ?? 0)
    }
    private var seenRevision=SystemInfo.revision
    private var probeRunning=false
    private var pendingProbe=false
    private var wakeObserver:NSObjectProtocol?
    private static let probeQueue=DispatchQueue(label:"local.shiftcontrol.intel.availability",qos:.utility)
    private var initialTarget=SystemInfo.factoryEPP ?? EPPPresets.defaults[.balanced]
    @Published private(set) var presets = EPPPresets.load()
    @Published private var pickedPreset: PresetKind?
    @Published var editingPresets = false
    @Published private(set) var automation = PowerAutomation.current()
    private var lastSwitch: SwitchReport?
    @Published private(set) var automaticIssue:String?
    @Published private var lastAutomaticCheck:TimeInterval?
    private var assignedEPP:Int? {
        guard access.supported,let supply else {return nil}
        return automation.rules?.value(for:supply)
    }
    var verificationLabel:String {
        guard let time=lastAutomaticCheck,reading != nil,assignedEPP != nil else {return "Last verified EPP"}
        return "Auto verified · "+DateFormatter.localizedString(from:Date(timeIntervalSince1970:time),dateStyle:.none,timeStyle:.medium)
    }
    func shouldReapply(_ n:Int) -> Bool {
        if let r=reading, r.revision==SystemInfo.revision, r.isUniform && r.value==n {return true}
        return automaticIssue != nil && assignedEPP==n
    }
    func applyManually(_ n:Int) {
        run(shouldReapply(n) ? .reapply(n) : .apply(n))
    }
    private var switchDeadline:Date?
    private var manualVerification:TimeInterval?
    private var invalidatedReading:Reading?
    // A suggested starting target is distinct from a confirmed policy reading.
    @Published var text = String(SystemInfo.factoryEPP ?? EPPPresets.defaults[.balanced])
    @Published var angleValue = SystemInfo.factoryEPP ?? EPPPresets.defaults[.balanced]
    @Published var reading: Reading?
    @Published var inspection:TableSnapshot?
    @Published var busy = false {
        didSet { if oldValue && !busy { requestSupportRefresh(checkPower:true) } }
    }
    @Published var note: String?
    @Published var trouble: String?
    @Published var loads = [Double]()
    @Published var source = SystemInfo.battery().display
    @Published var thermal = ProcessInfo.processInfo.thermalState
    @Published var lowPower = SystemInfo.livePower ?? false
    @Published private var turbo=TurboStatus.current()
    var turboDisabled:Bool? { turbo.disabled }
    var turboSummary:String { turbo.summary }
    var canChangeTurbo:Bool { turboDisabled != nil && !busy && !editingPresets }
    var canChangePower:Bool { access.lowPowerSupported && SystemInfo.livePower != nil && supply != nil && !busy }
    var powerSummary:String {
        guard access.lowPowerSupported else {return "Low Power Mode is unavailable on this Mac or macOS version."}
        guard SystemInfo.livePower != nil else {return "Waiting for macOS to report Low Power Mode."}
        guard let supply else {return "Waiting for macOS to identify the power source."}
        return "Changes only the setting for \(supply.description). This preference persists after restart."
    }
    @Published var cap: Int?
    @Published var supply=Supply.active()
    @Published var changingPower=false
    @Published var changingStartup=false
    @Published var startup=StartupState.current()
    private var startupRefresh=0
    @Published var history=History()
    private let live=LiveMonitor()
    #if SNAPSHOT
    var previewTurboRequest:Bool?
    private var simulatedTurbo=false
    func previewTurbo(_ disabled:Bool?) {
        simulatedTurbo=true
        turbo=disabled.map { .available(base:2300,peak:4800,disabled:$0) } ?? .unavailable("Turbo Boost unavailable.")
        previewTurboRequest=nil
    }
    var previewPowerRequest:Bool?
    var previewStartupRequest:Bool?
    var previewSwitchRequests = [PowerRules?]()
    var previewActions = [[String]]()
    func previewAccess(_ state:ControlSupport) { updateSupport(state) }
    func previewWake(readAt:TimeInterval?,wakeAt:TimeInterval) {
        seenWake=nil
        manualVerification=readAt
        observeWake(wakeAt)
    }
    func exerciseSwitchReports() {
        guard let revision=SystemInfo.revision,let factory=SystemInfo.factoryEPP,let boot else {preconditionFailure("Missing simulated session")}
        let rules=PowerAssignments(battery:.efficiency,adapter:.performance)
            .rules(using:EPPPresets(performance:"128",balanced:"160",efficiency:"185")!)
        let priorSupply=supply
        supply = .battery
        automation = .installed(rules)
        func consume(_ time:Double,_ now:Double,_ wake:Double?=nil,initial:Bool=false,failed:Bool=false) {
            let status=SwitchReport(boot:boot,supply:.battery,kind:.efficiency,value:185,
                                    revision:failed ? 0 : revision,modifiedAt:time,manual:false)
            consumeSwitch(status,source:.battery,target:185,initial:initial,wake:wake,now:now)
        }
        manualVerification=nil
        consume(100,101,initial:true)
        precondition(number==185 && reading?.value==185 && automaticIssue==nil)
        edit("73")
        note="Power presets saved."
        consume(160,161)
        precondition(number==73 && note=="Power presets saved." && lastAutomaticCheck==160)
        consume(160,300)
        precondition(number==73 && reading==nil && automaticIssue != nil && shouldReapply(185))
        refreshStartup(initial:true)
        precondition(reading==nil)
        repairSwitch()
        precondition(previewActions==[["switch-upgrade"]])
        previewActions=[]
        consume(305,306)
        precondition(number==73 && reading?.value==185 && automaticIssue==nil)
        reading=Reading(levels:[factory,factory,0,factory,factory,factory,factory,factory],revision:revision)
        manualVerification=310
        consume(305,311,initial:true)
        precondition(reading?.isStock==true && automaticIssue != nil)
        consume(320,321)
        precondition(reading?.value==185 && automaticIssue==nil)
        consume(320,325,323)
        precondition(reading==nil)
        consume(326,327,323)
        precondition(reading?.value==185 && number==73)
        consume(330,331,323,failed:true)
        precondition(reading==nil && automaticIssue != nil)
        consumeSwitch(nil,source:.battery,target:185,initial:true,wake:nil,now:333)
        precondition(number==185 && reading==nil)
        consume(340,341)
        precondition(automaticIssue==nil && reading?.value==185)
        // The helper keeps a deliberate manual exception through wake.
        // Neither the assigned target nor a pre-wake reading proves its EPP.
        let manual=Reading(levels:Array(repeating:44,count:8),revision:revision)
        func marker(_ time:Double,_ now:Double,_ boundary:Double,initial:Bool=false) {
            let status=SwitchReport(boot:boot,supply:.battery,kind:.efficiency,value:185,
                                    revision:revision,modifiedAt:time,manual:true)
            consumeSwitch(status,source:.battery,target:185,initial:initial,wake:boundary,now:now)
            precondition(automaticIssue==nil && lastAutomaticCheck==nil && switchDeadline==nil && number==73)
        }
        reading=manual
        manualVerification=350
        edit("73")
        marker(350,361,360,initial:true)
        marker(350,380,360)
        precondition(reading==nil && note=="Manual override. Use Read EPP.")
        reading=manual
        manualVerification=381
        note="EPP 44 read from macOS."
        marker(350,382,360)
        marker(390,540,360) // Daemon restart and two missed SS1 intervals.
        precondition(reading==manual && note=="EPP 44 read from macOS.")
        marker(390,551,550) // A later macOS override invalidates the direct evidence.
        precondition(reading==nil)
        print("Passed dashboard expiry, missing and failed reports, manual exceptions, repair, wake and pending dial edits.")
        supply=priorSupply
        lastAutomaticCheck=nil
        automaticIssue=nil
        lastSwitch=nil
        automation = .off
        reading=nil
    }
    func prepareControlTests() {
        presets = .defaults
        automation = .off
        pickedPreset=nil
    }
    #endif
    var number: Int? { parseEPP(text) }
    var selectedPreset: PresetKind? {
        guard let n=number else { return nil }
        if let picked=pickedPreset, presets[picked]==n { return picked }
        let matches=presets.matches(n)
        return matches.count==1 ? matches.first : nil
    }
    var dialCaption: String {
        guard let n=number else { return "Invalid value" }
        if let kind=selectedPreset { return kind.title }
        return presets.matches(n).isEmpty ? "Custom" : "Shared value"
    }
    var load: Double? { loads.isEmpty ? nil : loads.reduce(0,+)/Double(loads.count) }
    let sampler = LoadSampler()
    private var timer: Timer?
    var monitoring: Bool { timer != nil }
    var unchanged: Bool {
        guard let n=number else { return false }
        return isApplied(n)
    }
    func isApplied(_ n:Int) -> Bool {
        guard let r=reading,r.revision==SystemInfo.revision else { return false }
        // A manual read may match the dial while the boot profile still differs.
        // Keep Apply available so the user can explicitly save this value.
        if let saved=startup.record, !saved.confirmed(boot,r.revision) || saved.reading != r {
            return false
        }
        return r.isUniform && n==r.value
    }
    private var boot: String? { SystemInfo.text("kern.bootsessionuuid") }
    private let cacheKey = "LastConfirmedPolicy"
    private struct Saved: Codable { let boot:String; let reading:Reading; let verifiedAt:TimeInterval? }
    init() {
        _=sampler.read()
        if access.systemOverride != nil {
            lastOverride=Date().timeIntervalSince1970
            UserDefaults.standard.removeObject(forKey:cacheKey)
        }
        if access.supported, let data=UserDefaults.standard.data(forKey:cacheKey),
           let saved=try? JSONDecoder().decode(Saved.self,from:data),
           saved.boot==boot, saved.reading.revision==SystemInfo.revision, saved.reading.levels.count==8,
           PolicyEvidence.current(saved.verifiedAt,since:seenWake,now:Date().timeIntervalSince1970),
           saved.reading.levels.allSatisfy({ (0...255).contains($0) }) {
            reading=saved.reading
            manualVerification=saved.verifiedAt
            select(saved.reading.value)
        }
        refreshStartup(initial:true)
        refreshPower(mark:false)
        #if SNAPSHOT
        if (CommandLine.arguments.contains("--design-preview") || CommandLine.arguments.contains("--design-tests")),
           let source=UserDefaults(suiteName:"local.shiftcontrol.intel") {
            presets=EPPPresets.load(from:source)
            refreshSwitch(initial:true)
        } else {
            automation = .off
        }
        #else
        refreshSwitch(initial:true)
        wakeObserver=NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didWakeNotification,object:nil,queue:.main
        ) { [weak self] _ in
            guard let self else {return}
            let stamp=SwitchReport.lastWake ?? Date().timeIntervalSince1970
            self.observeWake(stamp)
            self.refreshPower(mark:false)
            self.requestSupportRefresh(checkPower:true)
        }
        #endif
        startMonitoring()
    }
    private func startMonitoring() {
        guard timer==nil else {return}
        sampleSensors()
        let t=Timer(timeInterval:1,repeats:true) { [weak self] _ in self?.sample() }
        t.tolerance=0.08
        RunLoop.main.add(t,forMode:.common)
        RunLoop.main.add(t,forMode:.eventTracking)
        timer=t
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { [weak self] in
            guard let self, self.monitoring else {return}
            self.loads=self.sampler.read()
        }
    }
    deinit {
        timer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }
    private func requestSupportRefresh(checkPower:Bool=false) {
        #if !SNAPSHOT
        guard !probeRunning && !busy else {pendingProbe=true; return}
        probeRunning=true
        // pmset reads both power profiles. Do not start a process on each tick.
        let cachedPower=checkPower ? nil : access.lowPowerSupported
        Self.probeQueue.async { [weak self] in
            let next=ControlSupport.probe(knownPower:cachedPower)
            DispatchQueue.main.async {
                guard let self else {return}
                self.probeRunning=false
                if self.busy || self.pendingProbe {
                    self.pendingProbe=false
                    self.requestSupportRefresh(checkPower:true)
                } else {
                    self.updateSupport(next)
                }
            }
        }
        #endif
    }
    private func updateSupport(_ next:ControlSupport) {
        guard access != next else {return}
        let prior=access
        SystemInfo.publish(next)
        access=next
        if inspection?.isCurrent(next,revision:SystemInfo.revision)==false { inspection=nil }
        if next.systemOverride != nil {lastOverride=Date().timeIntervalSince1970}
        if prior.factoryEPP != next.factoryEPP {
            if reading != nil {clearReading()}
            lastSwitch=nil
            lastAutomaticCheck=nil
            automaticIssue=nil
            switchDeadline=nil
            note=nil
            if let factory=next.factoryEPP {
                // Leave typed and selected targets alone while the service starts.
                if number==initialTarget && pickedPreset==nil && invalidatedReading==nil {select(factory)}
                initialTarget=factory
                #if !SNAPSHOT
                automation=PowerAutomation.current()
                refreshStartup(force:true)
                refreshSwitch()
                #endif
            }
        }
    }
    private func observeWake(_ stamp:TimeInterval?) {
        guard let stamp,stamp>(seenWake ?? 0) else {return}
        seenWake=stamp
        inspection=nil
        lastSwitch=nil
        lastAutomaticCheck=nil
        switchDeadline=nil
        automaticIssue=nil
        if reading != nil && !PolicyEvidence.current(manualVerification,since:stamp,now:Date().timeIntervalSince1970) {
            clearReading()
            note="Mac woke from sleep. Read EPP to verify the current setting."
        }
    }
    func setMonitoring(_ enabled:Bool) {
        guard enabled != monitoring else {return}
        if !enabled {
            timer?.invalidate()
            timer=nil
            return
        }
        if let latest=history.samples.last, Date.timeIntervalSinceReferenceDate-latest.time>5 {
            history=History()
        }
        loads=[]
        _=sampler.read()
        refreshForDisplay()
        startMonitoring()
    }
    // The background jobs may have changed the active profile while the UI was asleep.
    func refreshForDisplay() {
        observeWake(SwitchReport.lastWake)
        requestSupportRefresh(checkPower:!access.lowPowerSupported)
        refreshPower()
        guard !busy else {return}
        #if !SNAPSHOT
        automation=PowerAutomation.current()
        refreshSwitch()
        #endif
        invalidateStaleReading()
        refreshStartup()
    }
    func showPresetEditor() {
        guard access.supported, !busy, !editingPresets else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        #if !SNAPSHOT
        automation=PowerAutomation.current()
        #endif
        editingPresets=true
    }
    func saveConfiguration(_ updated:EPPPresets, assignments:PowerAssignments,
                           completion:@escaping (String?) -> Void) {
        guard !busy else {return}
        // Removing installed jobs remains possible after an OS or hardware change.
        guard access.supported || (!assignments.enabled && automation.exists) else {
            completion(access.eppReason)
            return
        }
        let next:PowerRules? = assignments.enabled ? assignments.rules(using:updated) : nil
        let desired:PowerAutomation = next.map(PowerAutomation.installed) ?? .off
        if desired==automation {
            savePresets(updated)
            completion(nil)
            return
        }
        let previous=automation
        let finish:() -> Void = {
            if self.access.supported { self.savePresets(updated) }
            self.automation=desired
            self.automaticIssue=nil
            self.lastAutomaticCheck=nil
            if let source=self.supply, let value=next?.value(for:source),
               previous.rules?.value(for:source) != value || previous.rules?.assignments[source] != assignments[source] {
                self.lastSwitch=nil
                self.waitForSwitch(value)
            } else {
                self.switchDeadline=nil
                self.note=next==nil ? "Automatic switching off. Current EPP unchanged." : "Power presets saved."
            }
            completion(nil)
        }
        #if SNAPSHOT
        previewSwitchRequests.append(next)
        finish()
        #else
        busy=true
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try Admin.setSwitching(next)}
            DispatchQueue.main.async {
                self.busy=false
                self.automation=PowerAutomation.current()
                switch result {
                case .success:
                    guard self.automation==desired else {
                        completion("Could not verify the saved power presets. Reopen this editor to check them.")
                        return
                    }
                    finish()
                case .failure(let error): completion(error.localizedDescription)
                }
            }
        }
        #endif
    }
    func removeSwitching() {
        guard !busy, !editingPresets, automation.exists else {return}
        saveConfiguration(presets,assignments:PowerAssignments()) { [weak self] error in
            self?.trouble=error
        }
    }
    func savePresets(_ updated:EPPPresets) {
        guard !busy else {return}
        updated.save()
        presets=updated
        if let picked=pickedPreset, updated[picked] != number { pickedPreset=nil }
        note="Presets saved. Current EPP unchanged."
    }
    func selectPreset(_ kind:PresetKind) {
        select(presets[kind])
        pickedPreset=kind
    }
    func select(_ value:Int) {
        let n=min(255,max(0,value))
        if n != number { pickedPreset=nil }
        text=String(n)
        angleValue=n
        note=nil
    }
    func edit(_ string:String) {
        pickedPreset=nil
        text=string
        if let n=number { angleValue=n }
        note=nil
    }
    private func sampleSensors() {
        guard SystemInfo.intelMacBookPro else { return }
        live.poll { [weak self] sample in self?.history.add(sample) }
    }
    private func refreshPower(mark:Bool=true) {
        let (active,battery)=SystemInfo.battery()
        let changed=supply != active
        if changed { supply=active }
        if source != battery { source=battery }
        let info=ProcessInfo.processInfo
        if thermal != info.thermalState { thermal=info.thermalState }
        let saver=SystemInfo.livePower ?? lowPower
        if mark {
            if changed {
                requestSupportRefresh(checkPower:true)
                history.mark(active == .battery ? "Battery" : active == .adapter ? "AC power" : "Source changed")
                lastSwitch=nil
                lastAutomaticCheck=nil
                automaticIssue=nil
                switchDeadline=nil
                if access.supported,let active,let rules=automation.rules {
                    if let value=rules.value(for:active) {
                        waitForSwitch(value)
                    } else { note="Power source changed. Keeping current EPP." }
                }
            }
            else if lowPower != saver {
                requestSupportRefresh()
                history.mark(saver ? "Low Power on" : "Low Power off")
            }
        }
        if lowPower != saver { lowPower=saver }
        #if SNAPSHOT
        if simulatedTurbo {return}
        #endif
        let current=TurboStatus.current()
        if turbo != current {
            if mark,let disabled=current.disabled,turbo.disabled != nil {
                history.mark(disabled ? "Turbo off" : "Turbo allowed")
            }
            turbo=current
        }
        var limits=["soft","hard"]
        if saver { limits.append("lpm") }
        if SystemInfo.int("machdep.xcpm.tuib_enabled")==1 { limits.append("tuib") }
        let limit=limits.compactMap { SystemInfo.int("machdep.xcpm."+$0+"_plimit_max_100mhz_ratio") }
            .filter { (1...60).contains($0) }.min()
        if cap != limit { cap=limit }
    }
    private func waitForSwitch(_ value:Int) {
        // Sampling pauses when the window and menu are closed.
        switchDeadline=Date().addingTimeInterval(12)
        note="Waiting for automatic EPP \(value)…"
    }
    private func refreshSwitch(initial:Bool=false) {
        guard access.supported,let rules=automation.rules,let source=supply,let target=rules.value(for:source) else {
            if automaticIssue != nil {automaticIssue=nil}
            if lastAutomaticCheck != nil {lastAutomaticCheck=nil}
            return
        }
        let report=SwitchReport.current(rules:rules,session:boot)
        consumeSwitch(report,source:source,target:target,initial:initial,
                      wake:evidenceSince,now:Date().timeIntervalSince1970)
    }
    // A boot profile is a saved request, not proof the current power assignment
    // is still active. Only a recent matching daemon report or a later direct
    // read can confirm the live policy.
    private func consumeSwitch(_ report:SwitchReport?,source:Supply,target:Int,initial:Bool,
                               wake:TimeInterval?,now:TimeInterval) {
        let revision=SystemInfo.revision
        let current=report?.supply==source ? report : nil
        let state=current?.verification(since:wake,currentRevision:revision,now:now) ?? .pending
        let direct=manualVerification.map { $0 >= (wake ?? 0) && $0 >= (current?.modifiedAt ?? 0) &&
            $0 <= now+1 && now-$0 <= SwitchReport.maxAge && reading?.revision==revision } ?? false
        if state != .verified {
            if lastAutomaticCheck != nil { lastAutomaticCheck=nil }
            lastSwitch=nil
            if state == .manual {
                if automaticIssue != nil {automaticIssue=nil}
                switchDeadline=nil
                // SM1 only exempts this assignment. Keep a direct read from
                // the current policy even if a daemon restart retimed SM1.
                if let reading,reading.revision==revision,
                   PolicyEvidence.current(manualVerification,since:wake,now:now) {return}
                if reading != nil {clearReading()}
                if note != "Manual override. Use Read EPP." {note="Manual override. Use Read EPP."}
                return
            }
            if !direct,reading != nil {clearReading()}
            if initial && !direct {select(target)}
            if state == .beforeWake || state == .pending {
                if switchDeadline==nil && automaticIssue==nil { waitForSwitch(target) }
                if let deadline=switchDeadline,deadline.timeIntervalSince1970>now {return}
            }
            switchDeadline=nil
            let warning="Auto EPP \(target) unverified. Use Read EPP or Reapply."
            if automaticIssue != warning { automaticIssue=warning; note=nil }
            return
        }
        guard let report=current else {return}
        let recovering=automaticIssue != nil || switchDeadline != nil
        switchDeadline=nil
        if direct {
            // A later manual read may disagree despite an unchanged counter.
            if let r=reading, !r.isUniform || r.value != report.value {
                let warning="Auto EPP \(target) unverified. macOS reported a different policy."
                if automaticIssue != warning {automaticIssue=warning}
            } else if automaticIssue != nil {automaticIssue=nil}
            return
        }
        if automaticIssue != nil {automaticIssue=nil}
        guard report != lastSwitch || reading==nil || recovering else {return}
        let previous=lastSwitch
        lastSwitch=report
        lastAutomaticCheck=report.modifiedAt
        let confirmed=Reading(levels:Array(repeating:report.value,count:8),revision:report.revision)
        // Periodic confirmation must never commit a pending dial edit or replace
        // unrelated messages, such as a Low Power Mode change.
        if !initial && !recovering && reading==confirmed && previous?.kind==report.kind {return}
        startup=StartupState.current()
        let prior=reading ?? invalidatedReading
        let followDial=initial || number==prior?.value || (prior==nil && number==initialTarget)
        let changed=prior != confirmed
        manualVerification=nil
        reading=confirmed
        if followDial {
            select(report.value)
            if presets[report.kind]==report.value { pickedPreset=report.kind }
        }
        if !initial && changed { history.mark("EPP \(report.value)") }
        note="\(source == .battery ? "Battery" : "Plugged in") · \(report.kind.title) · EPP \(report.value) verified."
    }
    var startupSummary:String {
        if !access.supported {
            return startup.exists ? "Turn off to remove the installed startup helper." : access.eppReason
        }
        switch startup {
        case .off: return "Enable with administrator approval. Restore the last verified EPP on every restart without launching ShiftControl."
        case .incomplete: return "Startup files are incomplete. Turn this off to remove the helper."
        case .installed(let saved):
            let target=saved.reading.isStock ? "Apple defaults" : "EPP \(saved.reading.value)"
            return "\(target) is saved for restart. Use Apply EPP or Apple defaults to update it. Turn off to remove the helper."
        }
    }
    private func refreshStartup(initial:Bool=false,force:Bool=false) {
        let current=StartupState.current()
        if !initial && !force && current==startup { return }
        startup=current
        guard access.supported,assignedEPP==nil,manualVerification==nil,automation != .incomplete else {return}
        if let saved=current.record,
           saved.verifiedSinceWake(boot,SystemInfo.revision,wake:evidenceSince,now:Date().timeIntervalSince1970) {
            if initial || reading==nil {
                reading=saved.reading
                if initial || number==initialTarget {select(saved.reading.value)}
                note=saved.reading.isStock ? "Apple defaults verified and saved for restart." : "EPP \(saved.reading.value) verified and saved for restart."
            }
        } else if initial && current.exists {
            note="Startup EPP unverified. Use Read EPP."
        }
    }
    private func acceptsReply(_ reading:Reading, requestedAt:TimeInterval) -> Bool {
        observeWake(SwitchReport.lastWake)
        let overrideValue=SystemInfo.int("machdep.xcpm.epp_override")
        let now=Date().timeIntervalSince1970
        if let n=overrideValue,n>0 {lastOverride=now}
        guard access.supported,
              PolicyEvidence.acceptsReply(reading.revision,currentRevision:SystemInfo.revision,
                                          mode:SystemInfo.int("machdep.xcpm.mode"),
                                          pcps:SystemInfo.int("machdep.xcpm.pcps_mode"),overrideValue:overrideValue,
                                          requestedAt:requestedAt,since:evidenceSince,now:now) else {
            clearReading()
            requestSupportRefresh()
            return false
        }
        return true
    }
    func setStartup(_ enable:Bool) {
        guard !busy, enable != startup.exists, !enable || access.supported else {return}
        #if SNAPSHOT
        previewStartupRequest=enable
        #else
        busy=true
        changingStartup=true
        note=nil
        trouble=nil
        let requestedAt=Date().timeIntervalSince1970
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try Admin.setStartup(enable)}
            DispatchQueue.main.async {
                self.busy=false
                self.changingStartup=false
                self.startup=StartupState.current()
                switch result {
                case .success(let live):
                    if let verified=live {
                        guard self.acceptsReply(verified,requestedAt:requestedAt),
                              let record=self.startup.record,record.reading==verified,
                              record.confirmed(self.boot,SystemInfo.revision) else {
                            self.trouble="Could not confirm the startup profile. Check Restore EPP at boot."
                            return
                        }
                        self.reading=verified
                        self.manualVerification=Date().timeIntervalSince1970
                        self.note=verified.isStock ? "Apple defaults saved for restart." : "EPP \(verified.value) saved for restart."
                    } else if self.startup == .off {
                        self.note="Startup helper removed. Current EPP unchanged."
                    } else {
                        self.trouble="Some startup files remain. Please try removing the helper again."
                    }
                case .failure(ControlError.cancelled):self.note="Authorization cancelled."
                case .failure(let error):self.trouble=error.localizedDescription
                }
            }
        }
        #endif
    }
    private func sample() {
        let last=seenWake
        observeWake(SwitchReport.lastWake)
        if last != seenWake { requestSupportRefresh(checkPower:true) }
        let revision=SystemInfo.revision
        if revision != seenRevision || startupRefresh%5==4 {
            seenRevision=revision
            requestSupportRefresh(checkPower:startupRefresh%30==29 && !access.lowPowerSupported)
        }
        refreshPower()
        sampleSensors()
        startupRefresh+=1
        #if !SNAPSHOT
        if !busy {
            if startupRefresh%5==0 {automation=PowerAutomation.current()}
            if automation.exists {refreshSwitch()}
        }
        #endif
        if !busy && startupRefresh%5==0 {refreshStartup()}
        invalidateStaleReading()
        loads=sampler.read()
    }
    private func invalidateStaleReading() {
        if inspection?.isCurrent(access,revision:SystemInfo.revision)==false { inspection=nil }
        if !busy,let prior=reading, prior.revision != SystemInfo.revision {
            clearReading()
            if switchDeadline==nil {note="macOS reloaded its policy. Read EPP again."}
        }
    }
    private func clearReading() {
        if let reading { invalidatedReading=reading }
        reading=nil
        manualVerification=nil
        UserDefaults.standard.removeObject(forKey:cacheKey)
    }
    func repairSwitch() {
        guard !busy,!editingPresets,access.supported,automation.rules != nil else {return}
        #if SNAPSHOT
        previewActions.append(["switch-upgrade"])
        #else
        busy=true
        trouble=nil
        let requestedAt=Date().timeIntervalSince1970
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try Admin.repairSwitch()}
            DispatchQueue.main.async {
                self.busy=false
                self.lastSwitch=nil
                self.refreshForDisplay()
                switch result {
                case .success(let r):
                    guard self.acceptsReply(r,requestedAt:requestedAt), self.automation.rules != nil else {
                        self.trouble="Power changed during repair. Check the current EPP."
                        return
                    }
                    if self.reading==nil || self.reading != r {
                        self.reading=r
                        self.manualVerification=Date().timeIntervalSince1970
                    }
                    self.note="Auto Switch restarted. macOS reported EPP \(r.value)."
                case .failure(ControlError.cancelled): self.note="Authorization cancelled."
                case .failure(let error): self.trouble=error.localizedDescription
                }
            }
        }
        #endif
    }
    func setTurboDisabled(_ disabled:Bool) {
        guard canChangeTurbo,turboDisabled != disabled else { return }
        #if SNAPSHOT
        previewTurboRequest=disabled
        #else
        let before=turbo
        refreshPower()
        guard turbo==before else {
            trouble="The CPU limit changed. Check the switch and try again."
            return
        }
        busy=true
        note=nil
        trouble=nil
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try Admin.setTurboDisabled(disabled,from:before) }
            DispatchQueue.main.async {
                self.refreshPower()
                self.busy=false
                switch result {
                case .success:
                    guard self.turboDisabled==disabled else {
                        self.trouble="Could not confirm the live CPU limit. Check the Turbo Boost switch."
                        return
                    }
                    self.note=disabled ? "Turbo Boost disabled. CPU capped at base speed." : "Turbo Boost allowed. Normal CPU limit restored."
                case .failure(ControlError.cancelled):self.note="Authorization cancelled."
                case .failure(let error):self.trouble=error.localizedDescription
                }
            }
        }
        #endif
    }
    func setPower(_ enabled:Bool) {
        guard canChangePower,let target=supply,Supply.active()==target,enabled != lowPower else { return }
        #if SNAPSHOT
        previewPowerRequest=enabled
        #else
        busy=true
        changingPower=true
        note=nil
        trouble=nil
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try Admin.setPower(enabled,for:target) }
            DispatchQueue.main.async {
                self.refreshPower()
                self.changingPower=false
                self.busy=false
                switch result {
                case .success:
                    self.note="Low Power Mode \(enabled ? "on" : "off") for \(target.description)."
                case .failure(ControlError.cancelled): self.note="Authorization cancelled."
                case .failure(let error): self.trouble=error.localizedDescription
                }
            }
        }
        #endif
    }
    func inspectTable() {
        guard !busy,!editingPresets,access.canInspectOverride else {return}
        #if SNAPSHOT
        previewActions.append(["inspect-table"])
        #else
        busy=true
        note=nil
        trouble=nil
        let wake=seenWake
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try Admin.inspectTable() }
            DispatchQueue.main.async {
                self.busy=false
                switch result {
                case .success(let table):
                    self.observeWake(SwitchReport.lastWake)
                    guard self.seenWake==wake,
                          table.isCurrent(self.access,revision:SystemInfo.revision),
                          SystemInfo.int("machdep.xcpm.epp_override")==table.systemOverride else {
                        self.note="The CPU policy changed. Inspect the table again."
                        return
                    }
                    self.inspection=table
                case .failure(ControlError.cancelled):self.note="Authorization cancelled."
                case .failure(let error):self.trouble=error.localizedDescription
                }
            }
        }
        #endif
    }
    func run(_ action: Action) {
        guard !busy, !editingPresets, access.supported else { return }
        #if SNAPSHOT
        previewActions.append(action.arguments)
        print("Preview intercepted action", action.arguments)
        #else
        busy=true
        note=nil
        trouble=nil
        let requestedAt=Date().timeIntervalSince1970
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try Admin.execute(action) }
            DispatchQueue.main.async {
                self.busy=false
                self.startup=StartupState.current()
                switch result {
                case .success(let r):
                    guard self.acceptsReply(r,requestedAt:requestedAt) else {
                        self.note="The Mac woke or the CPU policy changed. Read EPP again."
                        return
                    }
                    self.reading=r
                    self.lastAutomaticCheck=nil
                    self.lastSwitch=nil
                    self.switchDeadline=nil
                    self.manualVerification=Date().timeIntervalSince1970
                    self.select(r.value)
                    if let id=self.boot, let data=try? JSONEncoder().encode(Saved(boot:id,reading:r,verifiedAt:self.manualVerification)) {
                        UserDefaults.standard.set(data,forKey:self.cacheKey)
                    }
                    switch action {
                    case .reapply:
                        self.history.mark("EPP \(r.value)")
                        self.note="EPP \(r.value) reapplied and verified across all eight settings."
                    case .apply: self.history.mark("EPP \(r.value)"); self.note=self.startup.record?.reading==r ? "EPP \(r.value) verified and saved for restart." : "EPP \(r.value) applied and verified."
                    case .read: self.note="EPP \(r.value) read from macOS."
                    case .restore: self.history.mark("Defaults"); self.note=self.startup.record?.reading==r ? "Apple defaults restored and saved for restart." : "Apple defaults restored and verified."
                    }
                case .failure(ControlError.cancelled): self.note="Authorization cancelled."
                case .failure(let error):
                    self.clearReading()
                    self.trouble=error.localizedDescription
                }
            }
        }
        #endif
    }
}
