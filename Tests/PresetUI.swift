import AppKit

// Compiled in Preview.app only. Mouse events stay inside its own windows.
func exercisePresets(window:NSWindow,model:Dashboard) {
    precondition(Bundle.main.bundleIdentifier == "local.shiftcontrol.intel.preview")
    let original=model.presets
    let boot=model.startup
    let reading=model.reading
    let current=model.number
    let edited=EPPPresets(performance:"25",balanced:"145",efficiency:"220")!
    var failures=0
    func expect(_ ok:Bool,_ what:String) {
        print(ok ? "Passed" : "FAILED",what)
        if !ok { failures+=1 }
    }
    func shot(_ window:NSWindow,_ name:String) {
        guard let view=window.contentView?.superview else { return }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        let data=rep.representation(using:.png,properties:[:])!
        try! data.write(to:URL(fileURLWithPath:"Build/"+name+".png"))
    }
    func click(_ w:NSWindow,_ x:CGFloat,_ y:CGFloat) {
        for t in [NSEvent.EventType.leftMouseUp,.leftMouseDown] {
            let event=NSEvent.mouseEvent(with:t,location:NSPoint(x:x,y:w.frame.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            if t == .leftMouseDown { w.sendEvent(event) }
            else { NSApp.postEvent(event,atStart:true) }
        }
    }
    func field(_ index:Int) {
        if let sheet=window.attachedSheet {
            click(sheet,sheet.frame.width-70,136+CGFloat(index)*51)
        }
    }
    func assign(_ source:Supply,_ slot:Int) {
        guard let s=window.attachedSheet else {expect(false,"editor open for choice");return}
        click(s,89+CGFloat(slot)*105,s.frame.height-(source == .battery ? 221 : 146))
    }
    func type(_ text:String) {
        guard let editor=window.attachedSheet?.firstResponder as? NSTextView else {
            expect(false,"editor focus for "+text);return
        }
        editor.selectAll(nil)
        editor.insertText(text,replacementRange:editor.selectedRange())
    }
    func action(_ x:CGFloat) {
        guard let s=window.attachedSheet else {expect(false,"editor open for action");return}
        click(s,x,s.frame.height-40)
    }
    func finish() {
        expect(model.startup==boot && model.reading==reading,"boot and current readings remained unchanged")
        expect(model.previewPowerRequest==nil && model.previewStartupRequest==nil,"no toggle requests")
        original.save()
        print("Preset UI failures:",failures)
        fflush(stdout)
        exit(failures==0 ? 0 : 1)
    }
    let actions:[()->Void]=[
        { model.savePresets(.defaults); model.note=nil },
        { shot(window,"presets-main"); click(window,343,124) },
        { if let s=window.attachedSheet {
                print("Sheet size",s.frame.size)
                shot(s,"presets-editor")
                field(0)
            } else { expect(false,"open editor");finish() } },
        { type("256") },
        { if let s=window.attachedSheet { shot(s,"presets-invalid") };action(423) },
        { expect(model.editingPresets && model.presets == .defaults,"invalid input blocks Save");field(0) },
        { type("25"); field(1) },
        { type("145");field(2) },
        { type("220") },
        { if let s=window.attachedSheet { shot(s,"presets-custom") };action(423) },
        { print("Stored values",model.presets.fields,"editing",model.editingPresets,"active",NSApp.isActive)
          expect(!model.editingPresets && model.presets==edited && EPPPresets.load()==edited,"save all three shortcuts")
          expect(model.number==current,"saving leaves target unchanged")
          click(window,95,447) },
        { expect(model.number==25 && model.dialCaption=="Performance","performance shortcut");click(window,219,447) },
        { expect(model.number==145 && model.dialCaption=="Balanced","balanced shortcut"); shot(window,"presets-selected");click(window,343,447) },
        { expect(model.number==220 && model.dialCaption=="Efficiency","efficiency shortcut");click(window,343,124) },
        { if let s=window.attachedSheet {click(s,403,38)} },
        { if let s=window.attachedSheet { shot(s,"presets-reset") };action(323) },
        { expect(model.presets==edited && EPPPresets.load()==edited && !model.editingPresets,"cancel discards reset");click(window,343,124) },
        { if let s=window.attachedSheet {click(s,403,38)} },
        { action(423) },
        { expect(model.presets == .defaults && EPPPresets.load() == .defaults && model.number==220 && model.dialCaption=="Custom","reset and save")
          expect(model.previewSwitchRequests.isEmpty,"plain preset edits require no background helper")
          click(window,343,124) },
        { assign(.battery,3) },
        { assign(.adapter,1) },
        { if let s=window.attachedSheet { shot(s,"power-choices") };action(423) },
        { expect(model.automation.rules?.arguments==["3","255","1","0"],"battery efficiency and AC performance")
          click(window,517,63) },
        { if let s=window.attachedSheet { shot(s,"power-saved") };field(2) },
        { type("205") },
        { action(423) },
        { expect(model.automation.rules?.arguments==["3","205","1","0"],"assigned preset edits propagate")
          click(window,343,124) },
        { assign(.adapter,0) },
        { action(423) },
        { expect(model.automation.rules?.arguments==["3","205","0","0"],"AC Keep current is distinct from EPP zero")
          click(window,343,124) },
        { assign(.battery,0) },
        { action(423) },
        { expect(model.automation == .off && model.previewSwitchRequests.count==4,"removing both assignments disables switching")
          click(window,343,124) },
        { if let s=window.attachedSheet {click(s,277,136)} },
        { action(423) },
        { expect((120...135).contains(model.presets[.performance]) && !model.editingPresets,"slider updates numeric preset")
          finish() }
    ]
    // Give each interaction its own run-loop turn, regardless of capture or animation cost.
    func next(_ index:Int) {
        guard actions.indices.contains(index) else {return}
        DispatchQueue.main.asyncAfter(deadline:.now()+(index==0 ? 1.2 : 0.48)) {
            actions[index]()
            next(index+1)
        }
    }
    next(0)
}
