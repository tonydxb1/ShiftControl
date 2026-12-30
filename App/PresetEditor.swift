import SwiftUI

extension PresetKind {
    var symbol: String {
        switch self {
        case .performance: return "bolt.fill"
        case .balanced: return "equal"
        case .efficiency: return "leaf.fill"
        }
    }
}

struct PresetEditor: View {
    @Environment(\.presentationMode) private var presentation
    @ObservedObject var model: Dashboard
    @State private var draft: [String:String]
    @State private var assignments: PowerAssignments
    @State private var error: String?
    @State private var focus: PresetKind?

    init(model: Dashboard) {
        self.model=model
        _draft = State(initialValue:model.presets.fields)
        _assignments = State(initialValue:model.automation.rules?.assignments ?? PowerAssignments())
    }

    private var validPresets: EPPPresets? { EPPPresets(fields:draft) }

    private func row(_ kind:PresetKind) -> some View {
        let n=parseEPP(draft[kind.rawValue] ?? "")
        let border:Color = n==nil ? Paint.orange : focus==kind ? Paint.mint : Paint.line
        return HStack(spacing:12) {
            Image(systemName:kind.symbol).foregroundColor(Paint.mint)
                .font(.system(size:14,weight:.medium)).frame(width:28,height:28)
                .background(RoundedRectangle(cornerRadius:8).fill(Paint.mint.opacity(0.09)))
            Text(kind.title).font(.system(size:13,weight:.medium)).frame(width:87,alignment:.leading)
            if let n {
                Slider(value:Binding(get:{ Double(parseEPP(draft[kind.rawValue] ?? "") ?? n) },set:{ value in
                    if focus != nil { NSApp.keyWindow?.makeFirstResponder(nil) }
                    error=nil
                    draft[kind.rawValue]=String(Int(value.rounded()))
                }),in:0...255)
                    .controlSize(.small)
                    .accessibilityLabel(kind.title+" EPP")
                    .accessibilityValue(String(n))
            } else {
                Text("Enter 0–255").font(.system(size:12,weight:.medium))
                    .foregroundColor(Paint.orange).frame(maxWidth:.infinity,alignment:.trailing)
            }
            TextField("EPP",text:Binding(get:{ draft[kind.rawValue] ?? "" },
                                         set:{ draft[kind.rawValue]=$0; error=nil }),
                      onEditingChanged:{ editing in
                          if editing { focus=kind } else if focus==kind { focus=nil }
                      })
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size:17,weight:.semibold,design:.rounded).monospacedDigit())
                .multilineTextAlignment(.center)
                .foregroundColor(n != nil ? Paint.ink : Paint.orange)
                .frame(width:65,height:32)
                .background(RoundedRectangle(cornerRadius:8).fill(Color.black.opacity(0.25)))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(border,lineWidth:1))
                .accessibilityLabel("\(kind.title) EPP, 0 to 255")
                .accessibilityIdentifier("preset."+kind.rawValue)
        }.frame(height:50)
    }

    private func save() {
        guard !model.busy,let values=validPresets else { return }
        error=nil
        model.saveConfiguration(values,assignments:assignments) { message in
            if let message { error=message } else { presentation.wrappedValue.dismiss() }
        }
    }

    private func assignment(_ source:Supply) -> some View {
        let label=source == .battery ? "On battery" : "Plugged in"
        let symbol:String
        if #available(macOS 12,*) {
            symbol=source == .battery ? "battery.50" : "powerplug.fill"
        } else {
            symbol=source == .battery ? "battery.100" : "bolt.fill"
        }
        return VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                Image(systemName:symbol)
                    .frame(width:19).foregroundColor(Paint.mint)
                Text(label).font(.system(size:13,weight:.medium))
                Spacer()
                if let kind=assignments[source],let value=parseEPP(draft[kind.rawValue] ?? "") {
                    Text("EPP \(value)").font(.body.monospacedDigit()).foregroundColor(Paint.mint)
                }
            }
            HStack(spacing:4) {
                ForEach([PresetKind?.none] + PresetKind.allCases.map { Optional($0) },id:\.self) { kind in
                    let selected=assignments[source]==kind
                    Button {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        error=nil
                        assignments[source]=kind
                    } label: {
                        Text(kind?.title ?? "Keep current")
                            .font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.9)
                            .frame(maxWidth:.infinity).frame(height:32).contentShape(Rectangle())
                    }.buttonStyle(InsetButton(selected:selected,radius:8))
                        .accessibilityLabel(label + ", " + (kind?.title ?? "Keep current"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }.frame(height:74)
    }

    private var explanation:String {
        if model.busy { return "Waiting for administrator approval…" }
        if validPresets==nil { return "Enter a whole number from 0 to 255 in each field." }
        if let error { return error }
        if !assignments.enabled {
            return model.automation.exists
                ? "Save to remove the switching helper. Your current EPP will stay the same."
                : "Choose a preset for either power source to switch automatically, even when ShiftControl is closed."
        }
        if let values=validPresets, assignments.rules(using:values)==model.automation.rules {
            return "Automatic switching is on. Choose Keep current for both power sources to turn it off."
        }
        return "Approve the background helper to apply the active preset now and when power changes, even with the app closed."
    }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text("Edit EPP presets").font(.system(size:20,weight:.semibold))
                Spacer()
                Button {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    error=nil
                    draft=EPPPresets.defaults.fields
                } label: {
                    Label("Reset values",systemImage:"arrow.counterclockwise")
                        .font(.system(size:12,weight:.medium)).padding(.horizontal,11).frame(height:28).contentShape(Rectangle())
                }.buttonStyle(InsetButton(radius:14))
                    .help("Restore the three preset shortcuts to their initial values. Choose Save to keep them.")
            }
            Text("Set each target from 0 to 255. Lower values favor performance. Higher values favor efficiency.")
                .font(.system(size:13)).lineSpacing(2).foregroundColor(Paint.muted)
                .fixedSize(horizontal:false,vertical:true).padding(.top,7).padding(.bottom,14)
            VStack(spacing:0) {
                ForEach(PresetKind.allCases,id:\.self) { kind in
                    if kind != .performance { Rectangle().fill(Paint.line).frame(height:1) }
                    row(kind)
                }
            }.padding(.horizontal,14).padding(.vertical,4).instrument(radius:14)
            HStack(spacing:8) {
                Image(systemName:"arrow.triangle.2.circlepath").foregroundColor(Paint.mint)
                Text("Automatic switching").font(.system(size:16,weight:.semibold))
            }.padding(.top,21).padding(.bottom,12)
            VStack(spacing:0) {
                assignment(.battery)
                Rectangle().fill(Paint.line).frame(height:1)
                assignment(.adapter)
            }.padding(.horizontal,14).padding(.vertical,4).instrument(radius:14)
            HStack(alignment:.firstTextBaseline,spacing:8) {
                if model.busy {ProgressView().controlSize(.small)}
                else {Image(systemName:error == nil && validPresets != nil ? "info.circle" : "exclamationmark.triangle")}
                Text(explanation).lineSpacing(2)
                    .fixedSize(horizontal:false,vertical:true)
            }.font(.system(size:12))
                .foregroundColor(validPresets==nil || error != nil ? Paint.orange : Paint.muted)
                .frame(maxWidth:.infinity,minHeight:42,alignment:.leading).padding(.top,8)
            HStack(spacing:10) {
                Spacer()
                Button { presentation.wrappedValue.dismiss() } label: {
                    Text("Cancel").frame(width:90,height:34).contentShape(Rectangle())
                }.buttonStyle(InsetButton(radius:17)).keyboardShortcut(.cancelAction)
                Button(action:save) {
                    Text("Save").fontWeight(.semibold).frame(width:90,height:34).contentShape(Rectangle())
                }.buttonStyle(InsetButton(strong:true,radius:17)).keyboardShortcut(.defaultAction)
                    .disabled(validPresets==nil)
            }.font(.system(size:13,weight:.medium)).padding(.top,12)
        }.padding(24).frame(width:492).background(Paint.base).foregroundColor(Paint.ink)
            .disabled(model.busy).protectedDuringSave(model.busy)
            .accentColor(Paint.mint).preferredColorScheme(.dark)
    }
}

private extension View {
    @ViewBuilder func protectedDuringSave(_ busy:Bool) -> some View {
        if #available(macOS 12,*) { interactiveDismissDisabled(busy) }
        else { self }
    }
}
