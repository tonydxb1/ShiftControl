import AppKit
import SwiftUI

// Run against the separately identified preview with all administrator actions
// intercepted. Operate only on this process's menu and dashboard.
func exerciseMenu(delegate:Delegate) {
    precondition(Bundle.main.bundleIdentifier == "local.shiftcontrol.intel.preview")
    let window=delegate.window!, model=delegate.model!, controller=delegate.status!
    let menu=controller.menu
    let original=model.presets
    let boot=model.startup
    let custom=EPPPresets(performance:"128",balanced:"160",efficiency:"185")!
    let revision=SystemInfo.revision!
    var failures=0
    var idleSamples=0
    func expect(_ success:Bool,_ what:String) {
        print(success ? "Passed" : "FAILED",what)
        if !success { failures+=1 }
        fflush(stdout)
    }
    func command(_ title:String) {
        guard let row=menu.items.first(where:{$0.title==title && $0.isEnabled}) else {
            expect(false,"menu command "+title);return
        }
        menu.performActionForItem(at:menu.index(of:row))
    }
    func refresh() { controller.menuWillOpen(menu);controller.menuDidClose(menu) }
    func preset(_ kind:PresetKind) -> NSMenuItem {
        menu.items.first(where:{$0.representedObject as? String==kind.rawValue})!
    }
    func verifyTrackedMenu() {
        let start=Date.timeIntervalSinceReferenceDate
        var sawMenu=false
        let close=Timer(timeInterval:2.6,repeats:false) { _ in
            sawMenu=controller.tracking
            let last=model.history.samples.last
            print("Menu samples",model.history.samples.filter { $0.time>start }.count,"monitoring",model.monitoring)
            expect(model.monitoring && (last?.time ?? 0)>start,"sensor updates during menu tracking")
            expect(last?.frequency != nil && last?.temperature != nil,"live GHz and temperature")
            if let header=menu.items.first?.view {
                header.layoutSubtreeIfNeeded()
                if let rep=header.bitmapImageRepForCachingDisplay(in:header.bounds) {
                    header.cacheDisplay(in:header.bounds,to:rep)
                    try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"Build/menu-summary.png"))
                }
            }
            menu.cancelTracking()
        }
        RunLoop.main.add(close,forMode:.common)
        RunLoop.main.add(close,forMode:.eventTracking)
        _=menu.popUp(positioning:nil,at:.zero,in:controller.item.button)
        close.invalidate()
        expect(sawMenu && !controller.tracking && !model.monitoring,"native menu tracking begins and ends")
    }
    var actions:[(Double,()->Void)]=[
        (0.6,{
            expect(window.isVisible && model.monitoring,"dashboard starts visible")
            expect(controller.item.isVisible && controller.item.button?.image != nil && controller.item.menu===menu,"menu bar icon and attached menu")
            model.savePresets(custom)
            model.reading=Reading(levels:Array(repeating:128,count:8),revision:revision)
            model.select(185)
            refresh()
            expect(preset(.performance).state == .on && preset(.efficiency).state == .off,"verified preset is independent of the dial")
            expect(preset(.balanced).title.contains("160"),"custom values appear in menu")
            command(preset(.performance).title)
            expect(model.previewActions==[["reapply","128"]],"checked preset requests one fresh authenticated write")
            model.reading=Reading(levels:[128,128,0,128,128,128,128,128],revision:revision)
            refresh()
            expect(preset(.performance).state == .off && preset(.performance).isEnabled,"Apple defaults are not the uniform 128 preset")
            model.busy=true
            refresh()
            expect(!preset(.efficiency).isEnabled && !menu.item(withTitle:"Quit ShiftControl")!.isEnabled,"busy controls disabled")
            model.busy=false
            model.reading=Reading(levels:Array(repeating:128,count:8),revision:revision)
            window.performClose(nil)
        }),
        (0.45,{
            expect(!window.isVisible && NSApp.activationPolicy() == .accessory && !model.monitoring,"red close removes Dock icon and pauses sensors")
            idleSamples=model.history.samples.count
        }),
        (1.3,{
            expect(idleSamples==model.history.samples.count,"no idle sensor sampling")
            verifyTrackedMenu()
        }),
        (0.25,{
            refresh()
            command(preset(.efficiency).title)
            command("Read EPP…")
            command("Low Power Mode")
            expect(model.previewActions==[["reapply","128"],["apply","185"],["read"]],"menu applies the requested value and reads EPP")
            expect(model.previewPowerRequest == !model.lowPower,"menu routes Low Power Mode")
            model.previewTurbo(false)
            refresh()
            command("Disable Turbo Boost")
            expect(model.previewTurboRequest==true && model.turboDisabled==false,"menu requests Turbo Boost suppression without assuming success")
            expect(!window.isVisible && !model.monitoring,"quick actions stay in the menu bar")
            command("Open ShiftControl")
        }),
        (0.6,{
            expect(window.isVisible && NSApp.activationPolicy() == .regular && model.monitoring,"open dashboard from menu")
            window.performClose(nil)
        }),
        (0.4,{ refresh();command("Edit Presets…") }),
        (0.75,{
            expect(window.isVisible && model.editingPresets && window.attachedSheet != nil,"edit presets from closed dashboard")
            model.editingPresets=false
        }),
        (0.5,{ window.performClose(nil) }),
        (0.45,{ _=delegate.applicationShouldHandleReopen(NSApp,hasVisibleWindows:false) }),
        (0.55,{
            expect(window.isVisible && model.monitoring && NSApp.activationPolicy() == .regular,"Finder reopen restores existing dashboard")
            expect(model.previewStartupRequest==nil && model.previewSwitchRequests.isEmpty && model.startup==boot,"no boot or switching requests")
            original.save()
            print("Menu UI failures:",failures)
            fflush(stdout)
            controller.remove()
            exit(failures==0 ? 0 : 1)
        })
    ]
    func next() {
        let (delay,action)=actions.removeFirst()
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) {
            action()
            if !actions.isEmpty {next()}
        }
    }
    next()
}

// Hidden preview. Administrator actions are intercepted by the SNAPSHOT build.
func exerciseCompatibility(delegate:Delegate) {
    precondition(Bundle.main.bundleIdentifier == "local.shiftcontrol.intel.preview")
    let model=delegate.model!, controller=delegate.status!, menu=controller.menu
    let edit=NSApp.mainMenu!.items[0].submenu!.item(withTitle:"Edit Presets…")!
    let original=model.access
    let absent=ControlSupport(factoryEPP:nil,eppReason:"Waiting for XCPM",lowPowerSupported:false)
    let overridden=ControlSupport(factoryEPP:nil,eppReason:"System override",lowPowerSupported:true,
                                  systemOverride:120,canInspectOverride:true)
    let ready=ControlSupport(factoryEPP:146,eppReason:"",lowPowerSupported:true)
    let base=Reading(levels:Array(repeating:185,count:8),revision:SystemInfo.revision ?? 1)
    model.prepareControlTests()
    model.startup = .off
    func expectRows(_ state:ControlSupport) {
        model.previewAccess(state)
        controller.menuWillOpen(menu)
        let rows=menu.items.filter {($0.representedObject as? String) != nil}
        precondition(rows.count==3)
        precondition(rows.allSatisfy {$0.isHidden != state.supported && $0.isEnabled == state.supported})
        precondition(edit.isHidden != state.supported)
        for title in ["Read EPP…","Edit Presets…"] {
            let row=menu.item(withTitle:title)!
            precondition(row.isHidden != state.supported && row.isEnabled==state.supported)
        }
        precondition(menu.item(withTitle:state.lowPowerSupported ? "Low Power Mode" : "Low Power Mode unavailable") != nil)
        precondition(model.access==state && SystemInfo.support==state)
        controller.menuDidClose(menu)
    }
    model.edit("73")
    // Turbo availability is independent of EPP and Low Power Mode. Only a
    // confirmed state may change the checkmark, even when the window is closed.
    model.previewTurbo(nil)
    expectRows(absent)
    let turbo=menu.item(withTitle:"Disable Turbo Boost (unavailable)")!
    precondition(!turbo.isEnabled && !turbo.isHidden && turbo.toolTip==model.turboSummary)
    model.previewTurbo(false)
    expectRows(absent)
    precondition(turbo.title=="Disable Turbo Boost" && turbo.isEnabled && turbo.state == .off)
    menu.performActionForItem(at:menu.index(of:turbo))
    precondition(model.previewTurboRequest==true && model.turboDisabled==false && turbo.state == .off)
    model.previewTurbo(true)
    expectRows(absent)
    precondition(turbo.state == .on && turbo.isEnabled && turbo.toolTip==model.turboSummary)
    menu.performActionForItem(at:menu.index(of:turbo))
    precondition(model.previewTurboRequest==false && model.turboDisabled==true && turbo.state == .on)
    model.busy=true
    expectRows(absent)
    precondition(!turbo.isEnabled && turbo.state == .on)
    model.busy=false
    model.previewTurbo(nil)
    expectRows(absent)
    precondition(!turbo.isEnabled && turbo.state == .off && model.number==73)
    precondition(model.previewPowerRequest==nil && model.previewStartupRequest==nil)
    model.inspectTable()
    precondition(model.previewActions.isEmpty)
    expectRows(ready)
    precondition(model.number==73 && SystemInfo.factoryEPP==146)
    model.reading=base
    expectRows(overridden)
    precondition(model.reading==nil && model.number==73 && model.access.lowPowerSupported)
    precondition(model.access.systemOverride==120 && model.access.eppReason.contains("120"))
    model.inspectTable()
    precondition(model.previewActions==[["inspect-table"]] && model.reading==nil && model.number==73)
    model.previewActions=[]
    let table=TableSnapshot(systemOverride:120,levels:[128,128,0,128,128,128,128,128],
                            revision:SystemInfo.revision ?? 1)
    let size=NSHostingView(rootView:TableInspectionView(table:table)).fittingSize
    precondition(abs(size.width-380)<1 && size.height>250 && size.height<600)
    model.inspection=table
    model.previewWake(readAt:nil,wakeAt:120)
    precondition(model.inspection==nil && model.number==73)
    model.inspection=table
    expectRows(ControlSupport(factoryEPP:nil,eppReason:"",lowPowerSupported:true,systemOverride:144))
    precondition(model.access.systemOverride==144 && model.reading==nil && model.inspection==nil)
    model.inspectTable()
    model.applyManually(185)
    precondition(model.previewActions.isEmpty)
    expectRows(ready)
    precondition(model.access.systemOverride==nil && model.reading==nil)
    model.reading=base
    model.previewWake(readAt:119,wakeAt:120)
    precondition(model.reading==nil && model.number==73)
    model.reading=base
    model.previewWake(readAt:nil,wakeAt:120)
    precondition(model.reading==nil)
    model.reading=base
    model.previewWake(readAt:121,wakeAt:120)
    precondition(model.reading==base && model.number==73)
    expectRows(original)
    precondition(model.previewActions.isEmpty && model.previewPowerRequest==nil && model.previewStartupRequest==nil)
    controller.remove()
    if original.supported, SystemInfo.revision != nil, SystemInfo.text("kern.bootsessionuuid") != nil {
        model.exerciseSwitchReports()
    }
    print("Passed Turbo Boost menu routing, runtime menu recovery, read-only override inspection, sheet sizing, dial preservation and wake checks.")
    fflush(stdout)
    exit(0)
}
