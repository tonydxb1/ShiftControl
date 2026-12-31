import SwiftUI

private struct ThreadMeter:View {
    let fraction:Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        let bars = VStack(spacing:2) {
            ForEach(0..<11,id:\.self) { _ in
                RoundedRectangle(cornerRadius:1.3,style:.continuous).frame(height:4)
            }
        }
        ZStack(alignment:.bottom) {
            bars.foregroundColor(Color.white.opacity(0.083))
            LinearGradient(colors:[Color(red:0.21,green:0.70,blue:0.68),Paint.mint],startPoint:.bottom,endPoint:.top)
                .frame(height:64).mask(bars)
                .mask(Rectangle().frame(height:64*max(0,min(1,fraction)))
                    .frame(height:64,alignment:.bottom)
                    .animation(reduceMotion ? nil : Paint.ease,value:fraction))
        }
    }
}

struct Monitoring:View {
    @ObservedObject var model: Dashboard
    private var thermal:(String,Color) {
        switch model.thermal {
        case .nominal: return ("Nominal",Paint.mint)
        case .fair: return ("Fair",Paint.ink)
        case .serious: return ("Serious",Paint.orange)
        case .critical: return ("Critical",.red)
        @unknown default: return ("Unknown",Paint.muted)
        }
    }
    private var headline:some View {
        HStack(spacing:8) {
            Image(systemName:"cpu").font(.system(size:16)).frame(width:19).foregroundColor(Paint.mint)
            Text("CPU load").font(.system(size:14,weight:.semibold))
            Spacer()
            HStack(alignment:.firstTextBaseline,spacing:4) {
                Text(model.load.map { "\(Int(($0*100).rounded()))" } ?? "—")
                    .font(.system(size:25,weight:.semibold,design:.rounded).monospacedDigit())
                Text("%").font(.system(size:13,weight:.medium)).foregroundColor(Paint.muted)
            }
        }
    }
    private var meters:some View {
        HStack(spacing:5) {
            ForEach(0..<min(32,SystemInfo.threads),id:\.self) { i in
                let load=model.loads.indices.contains(i) ? model.loads[i] : nil
                let text=load.map { "\(Int(($0*100).rounded()))%" } ?? "Sampling…"
                ThreadMeter(fraction:load ?? 0)
                    .help("Thread \(i+1)   \(text)")
                    .accessibilityElement(children:.ignore).accessibilityLabel("Thread \(i+1)").accessibilityValue(text)
            }
        }.frame(height:64)
    }
    var body:some View {
        VStack(spacing:10) {
            headline
            meters
            HStack(spacing:6) {
                Text("Thermal state").foregroundColor(Paint.muted)
                Circle().fill(thermal.1).frame(width:6,height:6)
                Text(thermal.0).fontWeight(.medium)
                    .help("Thermal pressure reported by macOS.")
                Spacer()
                if let cap=model.cap {
                    Text(model.lowPower && model.turboDisabled != true ? "Low power limit" : "CPU limit").foregroundColor(Paint.muted)
                    Text(String(format:"%.1f GHz", Double(cap)/10)).fontWeight(.medium)
                        .help("The configured upper CPU ratio reported by macOS. Actual clock speed varies.")
                }
            }.font(.system(size:12)).lineLimit(1)
        }.padding(.horizontal,18).frame(width:388,height:158)
    }
}

private struct VerifiedEPP:View {
    @ObservedObject var model:Dashboard
    var body:some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:4) {
                Text(model.verificationLabel).font(.system(size:12,weight:.medium)).foregroundColor(Paint.muted)
                if let r=model.reading {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text("\(r.value)").font(.system(size:21,weight:.semibold,design:.rounded))
                        Text(r.kind).font(.system(size:12)).foregroundColor(Paint.muted)
                    }
                } else {
                    Text("Unverified").font(.system(size:14,weight:.medium)).frame(height:25)
                }
            }.help(model.reading.map { r in
                zip(["Default","Background","Short realtime","Kernel","Throughput 2","Throughput 3","Throughput 4","Throughput 5"],r.levels).map { "\($0)  \($1)" }.joined(separator:"\n")
            } ?? "Read the current policy to verify the EPP.")
            Spacer()
            Button {model.run(.read)} label: {
                Label("Read EPP",systemImage:"arrow.clockwise")
                    .font(.system(size:12,weight:.medium)).frame(width:104,height:32).contentShape(Rectangle())
            }.buttonStyle(InsetButton(radius:16))
                .disabled(model.busy || !model.access.supported)
                .help("Check the active macOS policy against this Mac’s factory profile and load its current EPP into the dial.")
        }.padding(.horizontal,20)
    }
}

private struct PowerControls:View {
    @ObservedObject var model:Dashboard
    var body:some View {
        HStack(spacing:0) {
            HStack(spacing:6) {
                Image(systemName:"leaf").foregroundColor(model.lowPower ? Paint.mint : Paint.muted)
                Text("Low Power Mode").lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength:0)
                if model.access.lowPowerSupported {
                    if model.changingPower { ProgressView().controlSize(.small) }
                    Toggle("Low Power Mode",isOn:Binding(get:{model.lowPower},set:{model.setPower($0)}))
                        .labelsHidden()
                        .disabled(!model.canChangePower)
                        .accessibilityLabel("Low Power Mode on " + (model.supply?.description ?? "current source"))
                } else {
                    Text("Unavailable").font(.system(size:12)).foregroundColor(Paint.muted)
                }
            }.help(model.powerSummary).frame(width:207)
            Rectangle().fill(Paint.line).frame(width:1,height:20).padding(.horizontal,27)
            HStack(spacing:6) {
                Image(systemName:"power").foregroundColor(model.startup.exists ? Paint.mint : Paint.muted)
                Text("Restore EPP at boot").lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength:0)
                if model.access.supported || model.startup.exists {
                    if model.changingStartup {ProgressView().controlSize(.small)}
                    Toggle("Restore EPP at boot",isOn:Binding(get:{model.startup.exists},set:{model.setStartup($0)}))
                        .labelsHidden()
                        .disabled(model.busy)
                        .accessibilityHint(model.startupSummary)
                } else {
                    Text("Unavailable").font(.system(size:12)).foregroundColor(Paint.muted)
                }
            }.help(model.startupSummary).frame(width:228)
            Rectangle().fill(Paint.line).frame(width:1,height:20).padding(.horizontal,27)
            HStack(spacing:6) {
                Image(systemName:"bolt.slash").foregroundColor(model.turboDisabled == true ? Paint.mint : Paint.muted)
                Text("Disable Turbo Boost").lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength:0)
                if let disabled=model.turboDisabled {
                    Toggle("Disable Turbo Boost",isOn:Binding(get:{disabled},set:model.setTurboDisabled))
                        .labelsHidden()
                        .disabled(!model.canChangeTurbo)
                        .accessibilityLabel("Disable Turbo Boost")
                        .accessibilityHint(model.turboSummary)
                } else {
                    Text("Unavailable").font(.system(size:12)).foregroundColor(Paint.muted)
                        .accessibilityHint(model.turboSummary)
                }
            }.help(model.turboSummary)
        }.font(.system(size:13,weight:.medium)).controlSize(.small).toggleStyle(SwitchToggleStyle())
            .padding(.horizontal,34).frame(height:56)
    }
}

struct HelpPanel: View {
    @ObservedObject var model:Dashboard
    @Environment(\.presentationMode) private var presentation
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if model.access.supported {
                Text("How Speed Shift works").font(.title2.bold())
                Text("Read EPP checks the active macOS policy against this Mac’s factory profile. Apply checks compatibility first, then sets the default and seven workloads, including real-time tasks.")
                Text("Drag or type 0–255. Lower values favor performance. Higher values favor efficiency. The white tick marks the last verified EPP. Reapply sends it again. Apple defaults restores this Mac’s factory EPP settings.")
                Text("Power and startup").font(.headline).foregroundColor(Paint.mint)
                Text("Edit presets (⌘,) assigns targets to battery or AC power. Auto Switch checks EPP on wake and every minute. Manual changes take priority until a power or policy change. Select Keep current for both to remove switching.")
                Text("Restore EPP at boot saves verified settings. Assigned power presets take priority. Turning off boot restore keeps automatic switching enabled.")
            } else {
                Text("CPU monitoring").font(.title2.bold())
                Text(model.access.eppReason)
                Text("macOS manages CPU speed. Load bars show how busy each logical processor is. Thermal state describes system-wide heat pressure.")
                Text("If a previous version installed Auto Switch or boot restore, use the dashboard to remove each helper separately.")
            }
            Text("Comparing settings").font(.headline).foregroundColor(Paint.mint)
            Text("Keep the workload steady for 10 seconds before and after a change. A dashed line marks each change. The arrow compares the two averages. Hover over the last minute of readings to inspect individual samples.")
            Text("Frequency averages active CPU time across reporting threads. CPU proximity measures near the processor and can be cooler than the die. Missing readings leave gaps. The CPU limit is a separate ceiling.")
            if model.access.lowPowerSupported {
                Text("Low Power Mode changes only the current power profile and persists across restarts.")
            }
            if model.turboDisabled != nil {
                Text("Disable Turbo Boost caps speed at the CPU’s base frequency on both power sources. Turn it off to allow boosting again. A restart clears the cap.")
            }
            HStack {
                Text("Manual changes require administrator approval.").font(.caption).foregroundColor(Paint.muted)
                Spacer()
                Button("Done") { presentation.wrappedValue.dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.font(.system(size:13)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            .padding(22).frame(width:426).background(Paint.base).foregroundColor(Paint.ink)
    }
}

struct TableInspectionView: View {
    let table:TableSnapshot
    @Environment(\.presentationMode) private var presentation
    private let names=["Base EPP","Background","Short real-time","Kernel",
                       "Throughput 2","Throughput 3","Throughput 4","Throughput 5"]
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("macOS EPP override").font(.system(size:17,weight:.semibold))
                Spacer()
                Text(String(table.systemOverride)).font(.system(size:22,weight:.semibold,design:.rounded))
                    .foregroundColor(Paint.orange)
            }
            Text("macOS controls EPP. These are the underlying workload settings. They may differ from the preference the CPU uses.")
                .foregroundColor(Paint.muted).fixedSize(horizontal:false,vertical:true)
            VStack(spacing:10) {
                ForEach(names.indices,id:\.self) { i in
                    HStack {
                        Text(names[i])
                        Spacer()
                        Text(String(table.levels[i])).font(.system(size:13,weight:.semibold,design:.monospaced))
                    }.accessibilityElement(children:.combine)
                }
            }.padding(16).background(RoundedRectangle(cornerRadius:12).fill(Paint.surface))
            HStack {
                Text("Read-only   ·   Revision \(table.revision)").foregroundColor(Paint.muted)
                Spacer()
                Button("Done") {presentation.wrappedValue.dismiss()}.keyboardShortcut(.defaultAction)
            }
        }.font(.system(size:13)).lineSpacing(2).padding(22).frame(width:380)
            .background(Paint.base).foregroundColor(Paint.ink)
    }
}

private struct MonitoringOverview: View {
    @ObservedObject var model:Dashboard
    private func detail(_ name:String,_ value:String) -> some View {
        HStack {
            Text(name).foregroundColor(Paint.muted)
            Spacer()
            Text(value).fontWeight(.medium)
        }.font(.system(size:13)).lineLimit(1).minimumScaleFactor(0.85)
    }
    var body:some View {
        let version=ProcessInfo.processInfo.operatingSystemVersion
        VStack(alignment:.leading,spacing:16) {
            Label("System overview",systemImage:"laptopcomputer").font(.system(size:17,weight:.semibold))
            VStack(spacing:14) {
                detail("Model",SystemInfo.machine)
                detail("macOS","\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)  ·  \(SystemInfo.build)")
                detail("Power source",model.source.0)
            }.padding(16).background(RoundedRectangle(cornerRadius:12).fill(Paint.surface))
            Rectangle().fill(Paint.line).frame(height:1)
            Label(model.access.systemOverride == nil ? "EPP controls unavailable" : "macOS controls EPP",systemImage:"info.circle")
                .font(.system(size:15,weight:.semibold)).foregroundColor(Paint.orange)
            Text(model.access.eppReason).fixedSize(horizontal:false,vertical:true)
            if model.access.canInspectOverride {
                Button(action:model.inspectTable) {
                    Label("Inspect workload table…",systemImage:"list.bullet")
                        .font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity).frame(height:34).contentShape(Rectangle())
                }.buttonStyle(InsetButton(radius:12))
                    .disabled(model.busy)
                    .help("Read all eight underlying settings with administrator approval. No settings will change.")
                    .sheet(item:$model.inspection) { TableInspectionView(table:$0) }
            } else {
                Text(model.access.lowPowerSupported
                     ? "Use Low Power Mode below to adjust energy use for the current power source. macOS manages CPU speed."
                     : "macOS manages CPU speed. You can still track CPU load and thermal state, and inspect any available sensor readings.")
                    .foregroundColor(Paint.muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            if model.automation.exists {
                Button(action:model.removeSwitching) {
                    Label("Remove Auto Switch…",systemImage:"trash")
                        .font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity).frame(height:34).contentShape(Rectangle())
                }.buttonStyle(InsetButton(radius:12))
                    .disabled(model.busy)
                    .help("Remove the installed switching helper with administrator approval.")
            }
        }.font(.system(size:14)).lineSpacing(2).padding(24)
            .frame(width:398,height:470,alignment:.topLeading).instrument()
    }
}

struct Panel: View {
    static let size=NSSize(width:842,height:660)
    private static let processorSymbol:String = {
        if #available(macOS 12,*) { return "cpu.fill" }
        return "cpu"
    }()
    @ObservedObject var model: Dashboard
    @State private var showHelp=false
    private var message:(String,String,Color) {
        if model.busy { return ("lock","Waiting for administrator approval…",Paint.muted) }
        if !model.access.supported {
            if let note=model.note {return ("info.circle",note,Paint.ink)}
            if model.startup.exists {return ("info.circle","Turn off Restore EPP at boot to remove the installed startup helper.",Paint.ink)}
            return ("info.circle","Close the window to monitor CPU activity from the menu bar.",Paint.muted)
        }
        guard let n=model.number else {return ("exclamationmark.circle","Enter a whole number from 0 to 255.",Paint.orange)}
        if model.automation == .incomplete {return ("exclamationmark.triangle","Automatic switching incomplete. Check Edit presets.",Paint.orange)}
        if let issue=model.automaticIssue {return ("exclamationmark.triangle",issue,Paint.orange)}
        if let note=model.note {
            let info=["cancelled","again","unverified","Waiting"].contains { note.contains($0) }
            return (info ? "info.circle" : "checkmark.circle",note,info ? Paint.orange : Paint.ink)
        }
        if model.startup == .incomplete {return ("exclamationmark.triangle","Startup configuration incomplete.",Paint.orange)}
        if let r=model.reading, n != r.value {
            return ("arrow.right.circle","EPP \(r.value) → \(n)   ·   Ready to apply",Paint.ink)
        }
        if let saved=model.startup.record {
            let target=saved.reading.isStock ? "Apple defaults" : "EPP \(saved.reading.value)"
            return ("arrow.clockwise","Saved for restart · "+target,Paint.ink)
        }
        if model.unchanged {return ("checkmark.circle","EPP matches all workloads.",Paint.mint)}
        if model.automation.rules != nil {return ("lock","Manual EPP applies until a power or policy change.",Paint.muted)}
        if model.reading==nil {return ("lock","Use Read EPP to check compatibility. Apply also checks before writing.",Paint.muted)}
        return ("lock","EPP applies to all workloads until restart.",Paint.muted)
    }
    private var header:some View {
        HStack(spacing:16) {
            Image(systemName:Self.processorSymbol).font(.system(size:24,weight:.regular))
                .foregroundColor(Paint.mint).frame(width:42,height:42).instrument(radius:12)
            VStack(alignment:.leading,spacing:4) {
                Text(SystemInfo.title).font(.system(size:17,weight:.semibold)).lineLimit(1)
                HStack(spacing:10) {
                    Text(SystemInfo.details).lineLimit(1).minimumScaleFactor(0.82)
                    Text("·").accessibilityHidden(true)
                    HStack(spacing:4) {
                        Text("SpeedStep")
                        Image(systemName:SystemInfo.step ? "checkmark.circle" : "minus.circle")
                            .foregroundColor(SystemInfo.step ? Paint.mint : Paint.muted)
                    }.fixedSize().accessibilityElement(children:.ignore)
                        .accessibilityLabel("Intel SpeedStep")
                        .accessibilityValue(SystemInfo.step ? "Supported" : "Unavailable")
                        .help(SystemInfo.step ? "This CPU supports Intel SpeedStep. macOS manages frequency selection." : "This CPU does not report Intel SpeedStep support.")
                }.font(.system(size:12)).foregroundColor(Paint.muted)
            }
            Spacer()
            if model.access.supported,let rules=model.automation.rules,let source=model.supply {
                let name=rules.assignments[source]?.title ?? "Keep current"
                Button(action:model.showPresetEditor) {
                    HStack(spacing:7) {
                        Image(systemName:"arrow.triangle.2.circlepath").foregroundColor(Paint.mint)
                        Text("Auto · \(name)")
                        Image(systemName:"chevron.down").font(.system(size:9,weight:.bold)).foregroundColor(Paint.muted)
                    }.font(.system(size:12,weight:.medium)).padding(.horizontal,12).frame(height:30).contentShape(Rectangle())
                }.buttonStyle(InsetButton(radius:15))
                    .disabled(model.busy)
                    .help("Edit the automatic power assignments. Auto Switch checks the active assignment after wake or a power change.")
            }
            Rectangle().fill(Paint.line).frame(width:1,height:18)
            HStack(spacing:7) {
                Image(systemName:model.source.1).font(.system(size:16))
                Text(model.source.0).font(.system(size:13,weight:.medium).monospacedDigit()).fixedSize()
            }
            Button {showHelp.toggle()} label: {
                Image(systemName:"questionmark").font(.system(size:13,weight:.semibold)).frame(width:28,height:28).contentShape(Rectangle())
            }.buttonStyle(InsetButton(radius:14))
                .help("About monitoring and available power controls")
                .accessibilityLabel("Help")
                .popover(isPresented:$showHelp,arrowEdge:.bottom) { HelpPanel(model:model) }
        }.padding(.horizontal,24).frame(height:70)
    }
    private var left:some View {
        VStack(spacing:0) {
            HStack {
                Text("Speed Shift").font(.system(size:17,weight:.semibold))
                    .help("Energy Performance Preference (EPP)")
                Spacer()
                Button(action:model.showPresetEditor) {
                    Label("Edit presets",systemImage:"slider.horizontal.3")
                        .font(.system(size:12,weight:.medium))
                        .padding(.horizontal,11).frame(height:28).contentShape(Rectangle())
                }.buttonStyle(InsetButton(radius:14))
                    .help("Set EPP presets and choose what applies on battery or when plugged in (⌘,)")
            }.padding(.horizontal,18).frame(height:52)
            Gauge(model:model)
            HStack(spacing:8) {
                ForEach(PresetKind.allCases,id:\.self) { kind in
                    Preset(model:model,kind:kind)
                }
            }.padding(.horizontal,16)
            Rectangle().fill(Paint.line).frame(height:1).padding(.horizontal,18).padding(.top,16)
            VerifiedEPP(model:model).frame(height:73)
        }.frame(width:398,height:470).instrument().disabled(model.busy)
    }
    @ViewBuilder private var eppActions:some View {
        let applied=model.number.map(model.shouldReapply) ?? false
        Group {
            Button {
                NSApp.keyWindow?.makeFirstResponder(nil)
                model.run(.restore)
            } label: {
                Label("Apple defaults",systemImage:"arrow.counterclockwise").font(.system(size:13,weight:.medium))
                    .frame(width:144,height:36).contentShape(Rectangle())
            }.buttonStyle(InsetButton(radius:18))
                .help("Restore this Mac’s factory EPP settings. Turbo Boost and Low Power Mode stay unchanged.")
            Button {
                NSApp.keyWindow?.makeFirstResponder(nil)
                if let n=model.number {model.applyManually(n)}
            } label: {
                HStack(spacing:6) {
                    if applied { Image(systemName:"arrow.clockwise").font(.system(size:12,weight:.bold)) }
                    Text(model.number.map { applied ? "Reapply \($0)" : "Apply EPP \($0)" } ?? "Apply EPP")
                }.font(.system(size:13,weight:.semibold).monospacedDigit()).frame(width:144,height:36).contentShape(Rectangle())
            }.buttonStyle(InsetButton(strong:true,radius:18))
                .disabled(model.number==nil)
                .keyboardShortcut(.return,modifiers:.command)
                .help(applied ? "Send EPP again with administrator approval and verify all eight values (⌘ Return)." : "Request and verify this EPP for the default and all seven workloads (⌘ Return).")
        }.disabled(model.busy)
    }
    private var footer:some View {
        let state=message
        return HStack(spacing:10) {
            if model.busy { ProgressView().controlSize(.small) }
            else {Image(systemName:state.0).foregroundColor(state.0=="checkmark.circle" ? Paint.mint : state.2).font(.system(size:15))}
            Text(state.1).font(.system(size:12,weight:.medium)).foregroundColor(state.2).lineLimit(2)
            Spacer()
            if model.access.supported {eppActions}
        }.padding(.horizontal,22).frame(height:64)
            .background(Paint.surface.opacity(0.44))
            .overlay(Rectangle().fill(Paint.line).frame(height:1),alignment:.top)
    }
    var body: some View {
        VStack(spacing:0) {
            header
            HStack(spacing:16) {
                if model.access.supported {left} else {MonitoringOverview(model:model)}
                VStack(spacing:12) {
                    Monitoring(model:model).instrument()
                    Trend(metric:.frequency,history:model.history).frame(width:388,height:144).instrument()
                    Trend(metric:.temperature,history:model.history).frame(width:388,height:144).instrument()
                }
            }
            PowerControls(model:model)
            footer
        }.frame(width:Self.size.width,height:Self.size.height)
            .background(Paint.base).foregroundColor(Paint.ink)
            .accentColor(Paint.mint).preferredColorScheme(.dark)
            .sheet(isPresented:$model.editingPresets) { PresetEditor(model:model) }
            .alert(isPresented:Binding(get:{model.trouble != nil},set:{ if !$0 {model.trouble=nil} })) {
                Alert(title:Text("ShiftControl"),message:Text(model.trouble ?? ""),dismissButton:.default(Text("OK")))
            }
    }
}
