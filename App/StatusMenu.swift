import AppKit
import Combine
import SwiftUI

// A read-only header keeps the menu live without replacing the native command
// rows (or moving the selected command) while the pointer is over the menu.
struct MenuSummary: View {
    @ObservedObject var model: Dashboard
    private var reading:Reading? {
        guard model.access.supported,let r=model.reading, r.revision==SystemInfo.revision else {return nil}
        return r
    }
    private var status:String {
        if model.busy { return "Waiting for administrator approval…" }
        if let n=model.access.systemOverride {return "macOS EPP override · \(n) · Read-only"}
        if !model.access.supported {return "EPP unavailable · Open for details"}
        if let issue=model.automaticIssue {return issue.components(separatedBy:". ").first ?? issue}
        if let n=model.note,n.contains("unverified") || n.contains("Waiting") || n.contains("cancelled") {return n}
        if let r=reading, !r.isUniform { return r.kind }
        if model.automation == .incomplete { return "Check automatic switching in Edit Presets" }
        if let rules=model.automation.rules,let supply=model.supply {
            return rules.menuStatus(for:supply,verified:reading)
        }
        if let r=reading {
            let names=model.presets.matches(r.value)
            return names.count==1 ? names[0].title : "All workloads"
        }
        return "Read EPP checks policy compatibility"
    }
    static let size=NSSize(width:306,height:134)
    private func metric(_ label:String,_ number:String,_ unit:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(label).foregroundColor(Paint.muted).font(.system(size:11,weight:.medium))
            HStack(alignment:.firstTextBaseline,spacing:3) {
                Text(number).font(.system(size:21,weight:.semibold,design:.rounded).monospacedDigit())
                if !unit.isEmpty { Text(unit).font(.system(size:11,weight:.medium)) }
            }.foregroundColor(color)
        }.fixedSize()
    }
    private var divider:some View {
        Rectangle().fill(Paint.line).frame(width:1,height:33)
    }
    var body: some View {
        let sample=model.history.samples.last
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:6) {
                Image(systemName:"speedometer").font(.system(size:15)).foregroundColor(Paint.mint)
                Text("ShiftControl").font(.system(size:14,weight:.semibold))
                Spacer()
                Image(systemName:model.source.1)
                Text(model.source.0).font(.system(size:12,weight:.medium).monospacedDigit())
            }.font(.system(size:12,weight:.medium))
            HStack(spacing:0) {
                if model.access.supported {
                    metric("Last EPP",reading.map { String($0.value) } ?? "—","",Paint.ink)
                } else {
                    metric("CPU load",model.load.map { String(Int(($0*100).rounded())) } ?? "—","%",Paint.ink)
                }
                Spacer()
                divider
                Spacer()
                metric("CPU speed",sample?.frequency.map(Metric.frequency.format) ?? "—","GHz",Paint.mint)
                Spacer()
                divider
                Spacer()
                metric(model.history.proximity ? "Near CPU" : "CPU temp",sample?.temperature.map(Metric.temperature.format) ?? "—","°C",Paint.orange)
            }
            HStack(spacing:6) {
                Image(systemName:status.hasPrefix("Auto ·") ? "arrow.triangle.2.circlepath" : "info.circle")
                    .foregroundColor(Paint.mint)
                Text(status).lineLimit(1).foregroundColor(Paint.muted).minimumScaleFactor(0.9)
            }.font(.system(size:12,weight:.medium))
        }.padding(.horizontal,16).frame(width:Self.size.width,height:Self.size.height)
            .foregroundColor(Paint.ink)
            .background(LinearGradient(colors:[Paint.panelTop,Paint.base],startPoint:.topLeading,endPoint:.bottomTrailing))
    }
}

final class StatusMenu: NSObject, NSMenuDelegate {
    let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    let menu=NSMenu(title:"ShiftControl")
    let model: Dashboard
    private(set) var tracking=false
    private var presets=[PresetKind:NSMenuItem]()
    private var eppRows=[NSMenuItem]()
    private var lowPower:NSMenuItem!
    private var turbo:NSMenuItem!
    private var read:NSMenuItem?
    private var repair:NSMenuItem?
    private var edit:NSMenuItem?
    private var quit:NSMenuItem!
    private var updateToken:AnyCancellable?
    var onVisibilityChange:(() -> Void)?
    var onOpen:((Bool) -> Void)?

    init(model:Dashboard) {
        self.model=model
        super.init()
        item.autosaveName="ShiftControl"
        let symbol=NSImage(systemSymbolName:"speedometer",accessibilityDescription:"ShiftControl")
        item.button?.image=symbol
        if symbol==nil {item.button?.title="SC"}
        item.button?.toolTip="ShiftControl"
        item.button?.setAccessibilityLabel("ShiftControl")
        menu.autoenablesItems=false
        let header=NSMenuItem()
        let summary=NSHostingView(rootView:MenuSummary(model:model))
        summary.frame=NSRect(origin:.zero,size:MenuSummary.size)
        header.view=summary
        header.isEnabled=false
        menu.addItem(header)
        menu.addItem(.separator())
        // A login-time XCPM failure can clear later. Keep stable menu items so
        // a running menu-bar-only app can regain all controls without a restart.
        let group=menu.addItem(withTitle:"Apply EPP preset",action:nil,keyEquivalent:"")
        group.isEnabled=false
        group.attributedTitle=NSAttributedString(string:"Apply EPP preset",attributes:[
            .font:NSFont.systemFont(ofSize:11,weight:.semibold),.foregroundColor:NSColor.secondaryLabelColor])
        eppRows.append(group)
        for kind in PresetKind.allCases {
            let row=command(kind.title,kind.symbol,#selector(apply(_:)))
            row.representedObject=kind.rawValue
            presets[kind]=row
            eppRows.append(row)
        }
        let divider=NSMenuItem.separator()
        menu.addItem(divider)
        eppRows.append(divider)
        lowPower=command("Low Power Mode","leaf",#selector(togglePower))
        turbo=command("Disable Turbo Boost","bolt.slash",#selector(toggleTurbo))
        read=command("Read EPP…","arrow.clockwise",#selector(readEPP))
        read?.toolTip="Check the active macOS policy against the stock profile and read EPP."
        repair=command("Repair Auto Switch…","wrench.and.screwdriver",#selector(repairSwitch))
        repair?.toolTip="Restart and verify the Auto Switch helper with administrator approval"
        edit=command("Edit Presets…","slider.horizontal.3",#selector(editPresets))
        menu.addItem(.separator())
        _=command("Open ShiftControl","macwindow",#selector(showWindow))
        quit=command("Quit ShiftControl","power",#selector(quitApp))
        menu.delegate=self
        item.menu=menu
        updateRows()
        updateToken=model.objectWillChange.sink { [weak self] _ in
            guard self?.tracking==true else { return }
            RunLoop.main.perform(inModes:[.common,.eventTracking]) { [weak self] in
                guard let self, self.tracking else {return}
                self.updateRows()
            }
        }
    }

    private func command(_ title:String,_ symbol:String,_ action:Selector) -> NSMenuItem {
        let row=menu.addItem(withTitle:title,action:action,keyEquivalent:"")
        row.target=self
        row.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
        return row
    }
    private var available:Bool { !model.busy && !model.editingPresets && model.trouble==nil }
    private func updateRows() {
        let visible=model.access.supported
        let supported=available && visible
        for row in eppRows {row.isHidden = !visible}
        read?.isHidden = !visible
        edit?.isHidden = !visible
        let revision=SystemInfo.revision
        for (kind,row) in presets {
            let n=model.presets[kind]
            let title="\(kind.title)   ·   \(n)"
            if row.title != title { row.title=title }
            let checked=model.reading.map { $0.revision==revision && $0.isUniform && $0.value==n } ?? false
            row.state=checked ? .on : .off
            row.isEnabled=supported
            row.toolTip=checked ? "Reapply EPP \(n) with administrator approval" : "Apply EPP \(n) with administrator approval"
        }
        lowPower.title=model.access.lowPowerSupported ? "Low Power Mode" : "Low Power Mode unavailable"
        lowPower.state=model.access.lowPowerSupported && model.lowPower ? .on : .off
        lowPower.isEnabled=available && model.canChangePower
        lowPower.toolTip=model.powerSummary
        turbo.title=model.turboDisabled == nil ? "Disable Turbo Boost (unavailable)" : "Disable Turbo Boost"
        turbo.state=model.turboDisabled == true ? .on : .off
        turbo.isEnabled=available && model.canChangeTurbo
        turbo.toolTip=model.turboSummary
        read?.isEnabled=supported
        let canRepair=model.automaticIssue != nil && model.automation.rules != nil
        repair?.isHidden = !visible || !canRepair
        repair?.isEnabled=supported && canRepair
        edit?.isEnabled=supported
        quit.isEnabled = !model.busy
    }
    func menuWillOpen(_ menu:NSMenu) {
        tracking=true
        let active=model.monitoring
        onVisibilityChange?()
        if active { model.refreshForDisplay() }
        updateRows()
    }
    func menuDidClose(_ menu:NSMenu) {
        tracking=false
        onVisibilityChange?()
    }
    @objc private func apply(_ row:NSMenuItem) {
        guard available,model.access.supported,let raw=row.representedObject as? String,
              let kind=PresetKind(rawValue:raw) else {return}
        let value=model.presets[kind]
        model.applyManually(value)
    }
    @objc private func togglePower() {
        guard available,let source=model.supply,Supply.active()==source else {return}
        model.setPower(!model.lowPower)
    }
    @objc private func toggleTurbo() {
        guard available,model.canChangeTurbo,let disabled=model.turboDisabled,
              disabled == (turbo.state == .on) else {return}
        model.setTurboDisabled(!disabled)
    }
    @objc private func repairSwitch() {
        if available && model.automaticIssue != nil { model.repairSwitch() }
    }
    @objc private func readEPP() {
        if available && model.access.supported { model.run(.read) }
    }
    @objc private func showWindow() { onOpen?(false) }
    @objc private func editPresets() { if available {onOpen?(true)} }
    @objc private func quitApp() { if !model.busy {NSApp.terminate(nil)} }

    func remove() {
        updateToken?.cancel()
        item.menu=nil
        NSStatusBar.system.removeStatusItem(item)
    }
}
