import AppKit
import SwiftUI
func runSnapshots(window:NSWindow,model:Dashboard) {
    if CommandLine.arguments.contains("--preset-tests") { exercisePresets(window:window,model:model); return }
    func capture(_ name:String) {
        let v = window.contentView!.superview!
        v.layoutSubtreeIfNeeded()
        v.displayIfNeeded()
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in:v.bounds,to:rep)
        let data=rep.representation(using:.png,properties:[:])!
        try! data.write(to:URL(fileURLWithPath:"Build/"+name+".png"))
    }
    if CommandLine.arguments.contains("--controls-only") {
        model.exerciseSwitchReports()
        model.prepareControlTests()
        model.select(0)
        DispatchQueue.main.asyncAfter(deadline:.now()+1.0) { exerciseControls(window:window,model:model) }
        return
    }
    let designTests=CommandLine.arguments.contains("--design-tests")
    if CommandLine.arguments.contains("--design-preview") || designTests {
        precondition(Bundle.main.bundleIdentifier == "local.shiftcontrol.intel.preview")
        DispatchQueue.main.asyncAfter(deadline:.now()+2.1) {capture("first")}
        DispatchQueue.main.asyncAfter(deadline:.now()+23.5) {
            capture("dashboard")
            print("Panel", window.frame.size, "Samples",model.history.samples.count, "Preset",model.dialCaption)
            let editor=NSHostingView(rootView:PresetEditor(model:model))
            editor.setFrameSize(editor.fittingSize)
            let summary=NSHostingView(rootView:MenuSummary(model:model))
            summary.setFrameSize(summary.fittingSize)
            for (name,view) in [("editor",editor as NSView),("summary",summary as NSView)] {
                let container=NSWindow(contentRect:view.bounds,styleMask:.borderless,backing:.buffered,defer:false)
                container.contentView=view
                container.alphaValue=0
                container.orderBack(nil)
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                view.cacheDisplay(in:view.bounds,to:rep)
                let data=rep.representation(using:.png,properties:[:])!
                try! data.write(to:URL(fileURLWithPath:"Build/"+name+".png"))
                container.orderOut(nil)
            }
            if designTests {
                model.prepareControlTests()
                checkDashboard()
                return
            }
            fflush(stdout)
            exit(0)
        }
        return
    }
    if CommandLine.arguments.contains("--layout-only") {
        model.previewTurbo(false)
        DispatchQueue.main.asyncAfter(deadline:.now()+3.4) {
            model.startup = .off
            model.setStartup(true)
            precondition(model.previewStartupRequest == true && model.startup == .off)
            capture("startup-off")
            let verified=Reading(levels:Array(repeating:185,count:8),revision:SystemInfo.revision ?? 7)
            model.select(185)
            model.reading=verified
            let saved=StartupRecord(boot:SystemInfo.text("kern.bootsessionuuid")!,reading:verified)
            model.startup = .installed(saved)
            precondition(model.unchanged)
            model.edit("52")
            precondition(model.startup.record == saved && !model.unchanged)
            model.select(185)
            model.setStartup(false)
            model.previewTurbo(true)
            precondition(model.previewStartupRequest == false && model.startup.record == saved)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                capture("startup-on")
                model.previewTurbo(nil)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                    capture("turbo-unavailable")
                    print("Passed intercepted startup switch on/off requests and Turbo Boost layouts.")
                    fflush(stdout)
                    exit(0)
                }
            }
        }
        return
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+14.4) { checkDashboard() }
    func checkDashboard() {
        print("CPU:",SystemInfo.cpu,"OS:",SystemInfo.build,"supported:",SystemInfo.supported,"Load:",model.loads.count,"Source:",model.source.0,"Cap:",model.cap ?? -1)
        let valid=model.history.samples.filter { $0.frequency != nil && $0.temperature != nil }
        print("Valid sensor pairs",valid.count,"mean GHz",model.history.mean(.frequency) as Any,"mean °C",model.history.mean(.temperature) as Any)
        capture("main")
        model.history.mark("EPP 128",at:model.history.now-6)
        model.previewPowerRequest=nil
        model.select(255)
        model.reading=Reading(levels:[128,128,0,128,128,128,128,128],revision:SystemInfo.revision ?? 0)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
            capture("target255")
            model.edit("256")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
                capture("invalid")
                model.select(0)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
                    capture("target0")
                    exerciseControls(window:window,model:model)
                }
            }
        }
    }
}

// Deliver mouse events to this preview window only. Its administrator actions are compiled out.
private func exerciseControls(window:NSWindow,model:Dashboard) {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps:true)
    var failed=0
    func expect(_ n:Int?,_ label:String) {
        if model.number != n { failed+=1; print("FAILED",label,"got",model.text,"expected",n as Any,"active",NSApp.isActive,window.isKeyWindow) }
        else {print("Passed",label,model.text)}
    }
    func mouse(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) {
        let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:window.frame.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        if y == 164 || y == 359 {window.sendEvent(event)} else {NSApp.postEvent(event,atStart:false)}
    }
    func click(_ x:CGFloat,_ y:CGFloat){
        mouse(.leftMouseDown,x,y); mouse(.leftMouseUp,x,y)
    }
    func type(_ value:String) {
        guard let editor=window.firstResponder as? NSTextView else {failed+=1; print("Field did not get focus"); return}
        editor.selectAll(nil)
        editor.insertText(value,replacementRange:editor.selectedRange())
    }
    let actions:[()->Void]=[
        {print("Window active",NSApp.isActive,window.isKeyWindow);click(343,447)},
        {expect(255,"Efficiency preset");click(95,447)},
        {expect(0,"Performance preset");click(219,447)},
        {expect(128,"Balanced preset");click(297,285)},
        {expect(129,"Increment");click(141,285)},
        {expect(128,"Decrement");mouse(.leftMouseDown,219,164);mouse(.leftMouseDragged,115,359);mouse(.leftMouseUp,115,359)},
        {expect(0,"Dial drag left");click(219,164)},
        {expect(128,"Dial midpoint");mouse(.leftMouseDown,219,164);mouse(.leftMouseDragged,323,359);mouse(.leftMouseUp,323,359)},
        {expect(255,"Dial drag right");click(219,285)},
        {type("37")},
        {expect(37,"Direct entry");type("256")},
        {expect(nil,"Range guard");type("0")},
        {expect(0,"Zero");type("255")},
        {expect(255,"Upper bound");model.reading=nil},
        {click(750,656)},
        {model.reading=Reading(levels:Array(repeating:255,count:8),revision:SystemInfo.revision!)},
        {click(750,656)},
        {click(346,532)},
        {click(594,656)},
        {if model.previewActions != [["apply","255"],["reapply","255"],["read"],["restore"]] {print("FAIL action routing",model.previewActions,"active",NSApp.isActive,window.isKeyWindow);failed+=1}
         else {print("Passed Apply, Reapply, Read and Apple defaults routing")}
         click(225,596)},
        {if model.previewPowerRequest != !model.lowPower { print("FAIL toggle request");failed+=1 } else { print("Passed power switch") }
         model.previewTurbo(false)},
        {click(792,596)},
        {if model.previewTurboRequest != true || model.turboDisabled != false {print("FAIL disable Turbo Boost request");failed+=1}
         else {print("Passed Disable Turbo Boost switch")}
         model.previewTurbo(true)},
        {click(792,596)},
        {if model.previewTurboRequest != false || model.turboDisabled != true {print("FAIL restore Turbo Boost request");failed+=1}
         else {print("Passed Restore Turbo Boost switch")}
         if model.history.samples.compactMap({$0.frequency}).count < 4 || model.history.samples.compactMap({$0.temperature}).count < 4 { print("FAIL sensors");failed+=1 }
         print("UI failures:",failed);fflush(stdout);exit(failed==0 ? 0:1)}
    ]
    func next(_ index:Int) {
        guard actions.indices.contains(index) else {return}
        DispatchQueue.main.asyncAfter(deadline:.now()+0.46) {
            actions[index]()
            next(index+1)
        }
    }
    next(0)
}
