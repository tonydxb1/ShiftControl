import SwiftUI
import AppKit
import Combine

final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    var window:NSWindow!
    var model:Dashboard!
    private(set) var status:StatusMenu?
    private var errorToken:AnyCancellable?
    private var supportToken:AnyCancellable?
    private var dashboardOpen=false
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.appearance=NSAppearance(named:.darkAqua)
        let menu=NSMenu()
        let main=NSMenu()
        let appItem=menu.addItem(withTitle:"ShiftControl",action:nil,keyEquivalent:"")
        menu.setSubmenu(main,for:appItem)
        main.addItem(withTitle:"About ShiftControl",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        main.addItem(.separator())
        let editPresetsItem=main.addItem(withTitle:"Edit Presets…",action:#selector(editPresets),keyEquivalent:",")
        editPresetsItem.target=self
        let editDivider=NSMenuItem.separator()
        main.addItem(editDivider)
        main.addItem(withTitle:"Hide ShiftControl",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        main.addItem(withTitle:"Quit ShiftControl",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenu(title:"Edit")
        let editItem=menu.addItem(withTitle:"Edit",action:nil,keyEquivalent:"")
        menu.setSubmenu(edit,for:editItem)
        edit.addItem(withTitle:"Undo",action:Selector(("undo:")),keyEquivalent:"z")
        edit.addItem(.separator())
        edit.addItem(withTitle:"Cut",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"Copy",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"Paste",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"Select All",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let windowMenu=NSMenu(title:"Window")
        menu.setSubmenu(windowMenu,for:menu.addItem(withTitle:"Window",action:nil,keyEquivalent:""))
        windowMenu.addItem(withTitle:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windowMenu.addItem(withTitle:"Close to Menu Bar",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu=menu
        model=Dashboard()
        supportToken=model.$access.sink { state in
            editPresetsItem.isHidden = !state.supported
            editDivider.isHidden = !state.supported
        }
        let view=NSHostingView(rootView:Panel(model:model))
        window=NSWindow(contentRect:NSRect(origin:.zero,size:Panel.size),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.contentView=view
        window.delegate=self
        window.title="ShiftControl"
        window.titlebarAppearsTransparent=true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed=false
        window.isRestorable=false
        window.standardWindowButton(.closeButton)?.toolTip="Close to the ShiftControl menu bar icon"
        window.backgroundColor=NSColor(Paint.base)
        window.center()
        #if SNAPSHOT
        if CommandLine.arguments.contains("--compatibility-tests") {
            installMenu()
            exerciseCompatibility(delegate:self)
            return
        }
        if (CommandLine.arguments.contains("--layout-only") || CommandLine.arguments.contains("--design-preview")) {
            window.alphaValue=0
            window.orderBack(nil)
            runSnapshots(window:window,model:model)
            return
        }
        #endif
        window.setFrameAutosaveName("ShiftControl")
        window.setContentSize(Panel.size)
        window.initialFirstResponder=view
        #if SNAPSHOT
        if CommandLine.arguments.contains("--menu-tests") { installMenu() }
        #else
        installMenu()
        if CommandLine.arguments.contains("--menu-bar") {
            model.setMonitoring(false)
            return
        }
        #endif
        showDashboard()
        window.makeFirstResponder(nil)
        #if SNAPSHOT
        if CommandLine.arguments.contains("--menu-tests") { exerciseMenu(delegate:self);return }
        runSnapshots(window:window,model:model)
        #endif
    }
    private func installMenu() {
        let controller=StatusMenu(model:model)
        status=controller
        controller.onVisibilityChange={ [weak self] in self?.updateMonitoring() }
        controller.onOpen={ [weak self] edit in
            self?.showDashboard()
            if edit { DispatchQueue.main.async { [weak self] in self?.editPresets() } }
        }
        // A failed operation must never leave an alert attached to an invisible parent.
        errorToken=model.$trouble.sink { [weak self] error in
            guard let self, error != nil else { return }
            if !self.dashboardOpen || self.window.isMiniaturized || NSApp.isHidden {
                self.showDashboard()
            }
        }
    }
    func showDashboard() {
        guard window != nil else { return }
        dashboardOpen=true
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        updateMonitoring()
    }
    private func updateMonitoring() {
        guard let model, let window else {return}
        model.setMonitoring(status?.tracking==true || (dashboardOpen && !window.isMiniaturized && !NSApp.isHidden))
    }
    func applicationDidHide(_ notification:Notification) { updateMonitoring() }
    func applicationDidUnhide(_ notification:Notification) { updateMonitoring() }
    func windowDidMiniaturize(_ notification:Notification) { updateMonitoring() }
    func windowDidDeminiaturize(_ notification:Notification) { updateMonitoring() }
    func windowWillClose(_ notification:Notification) {
        guard let closed=notification.object as? NSWindow, closed === window else {return}
        dashboardOpen=false
        updateMonitoring()
        if status != nil { NSApp.setActivationPolicy(.accessory) }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        showDashboard()
        return false
    }
    func applicationWillTerminate(_ notification:Notification) { status?.remove() }
    @objc private func editPresets() {
        model.showPresetEditor()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { !model.busy }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { status==nil }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if model.busy { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }
}
if CommandLine.arguments.dropFirst().first=="--compatibility" {
    CompatibilityReport.printReport()
    exit(0)
}
let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
#if SNAPSHOT
app.setActivationPolicy((CommandLine.arguments.contains("--compatibility-tests") || CommandLine.arguments.contains("--layout-only") || CommandLine.arguments.contains("--design-preview")) ? .accessory : .regular)
#else
app.setActivationPolicy(CommandLine.arguments.contains("--menu-bar") ? .accessory : .regular)
#endif
app.run()
