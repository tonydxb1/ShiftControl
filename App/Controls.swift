import SwiftUI

enum Paint {
    static let base = Color(red:0.065,green:0.078,blue:0.099)
    static let muted = Color(red:0.665,green:0.717,blue:0.769)
    static let ink = Color(red:0.947,green:0.962,blue:0.982)
    static let mint = Color(red:0.396,green:0.92,blue:0.785)
    static let line = Color.white.opacity(0.096)
    static let orange = Color(red:1,green:0.726,blue:0.426)
    static let surface = Color.white.opacity(0.055)
    static let panelTop = Color(red:0.129,green:0.151,blue:0.178)
    static let panelBottom = Color(red:0.094,green:0.111,blue:0.138)
    static let ease = Animation.timingCurve(0.19,0.82,0.24,1,duration:0.24)
}

extension View {
    func instrument(radius:CGFloat=17) -> some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        return background(
            shape.fill(LinearGradient(colors:[Paint.panelTop,Paint.panelBottom],startPoint:.topLeading,endPoint:.bottomTrailing))
                .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.14),.white.opacity(0.045),.white.opacity(0.065)],startPoint:.top,endPoint:.bottom)))
                .shadow(color:.black.opacity(0.24),radius:5,y:2)
        )
    }
}

struct InsetButton: ButtonStyle {
    var strong=false
    var selected=false
    var radius:CGFloat=10
    func makeBody(configuration:Configuration) -> some View {
        Face(label:configuration.label,pressed:configuration.isPressed,strong:strong,selected:selected,radius:radius)
    }
    private struct Face: View {
        let label:ButtonStyle.Configuration.Label
        let pressed:Bool, strong:Bool, selected:Bool
        let radius:CGFloat
        @State private var hovered=false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private var colors:[Color] {
            if strong && enabled {return [Color(red:0.59,green:0.99,blue:0.862),Paint.mint]}
            if selected || strong {return [Paint.mint.opacity(0.19),Paint.mint.opacity(0.08)]}
            return [.white.opacity(0.083),.white.opacity(0.033)]
        }
        private var foreground:Color {
            if strong && enabled { return Color(red:0.025,green:0.146,blue:0.135) }
            return selected || strong ? Paint.mint : Paint.ink
        }
        var body:some View {
            let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
            let edge:Color = strong && enabled ? .white : selected || strong ? Paint.mint : .white
            let lit=hovered && enabled
            label
                .foregroundColor(foreground)
                .background(shape.fill(LinearGradient(colors:colors,startPoint:.top,endPoint:.bottom))
                    .shadow(color:strong && enabled ? Paint.mint.opacity(0.13) : Color.black.opacity(0.12),radius:strong ? 7 : 2,y:1))
                .overlay(shape.fill(pressed ? .black.opacity(0.12) : .white.opacity(lit ? 0.065 : 0)))
                .overlay(shape.strokeBorder(LinearGradient(colors:[edge.opacity(selected ? 0.7 : strong ? 0.38 : 0.18),edge.opacity(selected ? 0.35 : strong ? 0.16 : 0.06)],startPoint:.top,endPoint:.bottom)))
                .overlay(shape.inset(by:-2).strokeBorder(focused ? Paint.mint : .clear,lineWidth:2))
                .opacity(enabled || strong ? 1 : 0.48)
                .contentShape(Rectangle())
                .scaleEffect(pressed && !reduceMotion ? 0.968 : 1)
                .onHover {hovered=$0}
                .animation(reduceMotion ? nil : Paint.ease,value:pressed)
                .animation(reduceMotion ? nil : Paint.ease,value:lit)
                .animation(reduceMotion ? nil : Paint.ease,value:selected)
        }
    }
}

private enum Scale {
    static let width: CGFloat=358, height: CGFloat=266, radius: CGFloat=125
    static let center=CGPoint(x:179,y:139)
    static let start=146.0, sweep=248.0
    static func angle(_ value:Double) -> Double { start+sweep*value/255 }
    static func point(_ angle:Double,_ radius:CGFloat) -> CGPoint {
        CGPoint(x:center.x+cos(angle * .pi / 180)*radius,y:center.y+sin(angle * .pi / 180)*radius)
    }
    static func arc(_ limit:Double) -> Path {
        var p=Path()
        p.addArc(center:center,radius:radius,startAngle:.degrees(start),endAngle:.degrees(limit),clockwise:false)
        return p
    }
    static func tick(_ angle:Double,_ inner:CGFloat,_ outer:CGFloat) -> Path {
        var p=Path()
        p.move(to:point(angle,inner))
        p.addLine(to:point(angle,outer))
        return p
    }
}

// One scale for the dial artwork, the drag gesture and the verified reference mark.
private struct DialFace:View,Animatable {
    var value:Double
    var verified:Int?
    var dragging:Bool
    var animatableData:Double {
        get {value}
        set {value=newValue}
    }
    private func unit(_ x:CGFloat,_ y:CGFloat) -> UnitPoint {
        UnitPoint(x:x/Scale.width,y:y/Scale.height)
    }
    private var face:some View {
        func metal(_ colors:[Color]) -> LinearGradient {
            LinearGradient(colors:colors,startPoint:unit(179,36),endPoint:unit(179,242))
        }
        func ring(_ r:CGFloat) -> Path {
            Path(ellipseIn:CGRect(x:Scale.center.x-r,y:Scale.center.y-r,width:2*r,height:2*r))
        }
        return ZStack {
            ring(102).fill(metal([.white.opacity(0.18),.black.opacity(0.7)]))
                .shadow(color:.black.opacity(0.55),radius:6,y:4)
            ring(102).stroke(metal([.white.opacity(0.28),.black.opacity(0.5)]))
            ring(99).fill(metal([Paint.panelTop,Paint.base]))
            ring(98).stroke(metal([.black.opacity(0.55),.white.opacity(0.12)]))
            ring(96).fill(RadialGradient(gradient:Gradient(colors:[Color(red:0.156,green:0.185,blue:0.211),Paint.panelBottom]),
                                         center:unit(179,62),startRadius:0,endRadius:172))
        }
    }
    // Batch the 81 ticks by style to keep the dial lightweight on Big Sur.
    private func ticks(_ end:Double) -> some View {
        var majorOn=Path(), majorOff=Path(), minorOn=Path(), minorOff=Path()
        for index in 0...80 {
            let degrees=Scale.start+Scale.sweep*Double(index)/80
            let major=index.isMultiple(of:10)
            let length:CGFloat=major ? 10 : index.isMultiple(of:5) ? 7 : 4
            let mark=Scale.tick(degrees,116-length,116)
            switch (major,degrees<=end) {
            case (true,true): majorOn.addPath(mark)
            case (true,false): majorOff.addPath(mark)
            case (false,true): minorOn.addPath(mark)
            case (false,false): minorOff.addPath(mark)
            }
        }
        let large=StrokeStyle(lineWidth:2,lineCap:.round)
        let small=StrokeStyle(lineWidth:1,lineCap:.round)
        return ZStack {
            majorOn.stroke(Paint.mint,style:large)
            majorOff.stroke(Color.white.opacity(0.58),style:large)
            minorOn.stroke(Paint.mint.opacity(0.72),style:small)
            minorOff.stroke(Color.white.opacity(0.27),style:small)
        }
    }
    var body:some View {
        let end=Scale.angle(value)
        let p=Scale.point(end,Scale.radius)
        let track=Scale.arc(Scale.start+Scale.sweep)
        let active=LinearGradient(colors:[Color(red:0.135,green:0.69,blue:0.694),Paint.mint,Color(red:0.75,green:1,blue:0.80)],
                                  startPoint:unit(52,176),endPoint:unit(300,30))
        let size:CGFloat=dragging ? 22 : 18
        ZStack {
            face
            track.stroke(Color.black.opacity(0.50),style:StrokeStyle(lineWidth:12,lineCap:.round))
            track.stroke(Color.white.opacity(0.13),style:StrokeStyle(lineWidth:8,lineCap:.round))
            if value>0 {
                Scale.arc(end).stroke(active,style:StrokeStyle(lineWidth:8,lineCap:.round))
                    .shadow(color:Paint.mint.opacity(0.32),radius:6)
            }
            ticks(end)
            if let verified,abs(value-Double(verified))>0.5 {
                Scale.tick(Scale.angle(Double(verified)),120,130).stroke(Color.white,style:StrokeStyle(lineWidth:2,lineCap:.round))
            }
            Circle().fill(Color.white).frame(width:size,height:size).shadow(color:.black.opacity(0.50),radius:3,y:1).position(p)
            Circle().fill(Color(red:0.1,green:0.72,blue:0.62)).frame(width:10,height:10).position(p)
        }
    }
}

struct Gauge: View {
    @ObservedObject var model: Dashboard
    @State private var editing=false
    @State private var dragging=false
    @State private var hover=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func bump(_ delta:Int) -> some View {
        Button {
            NSApp.keyWindow?.makeFirstResponder(nil)
            model.select(model.angleValue+delta)
        } label: {
            Image(systemName:delta<0 ? "minus":"plus")
                .font(.system(size:12,weight:.semibold)).frame(width:28,height:28).contentShape(Rectangle())
        }
        .buttonStyle(InsetButton(radius:14))
        .disabled(model.number != nil && (delta<0 ? model.angleValue==0 : model.angleValue==255))
        .accessibilityLabel(delta<0 ? "Decrease EPP" : "Increase EPP")
    }
    private var dial:some View {
        DialFace(value:Double(model.angleValue),verified:model.reading?.value,dragging:dragging)
            .animation(reduceMotion || dragging ? nil : Paint.ease,value:model.angleValue)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.local).onChanged { event in
                let x=event.location.x-Scale.center.x, y=event.location.y-Scale.center.y
                guard hypot(x,y)>92 || dragging else {return}
                var angle=atan2(y,x)*180 / .pi
                if angle<90 {angle+=360}
                let value=(angle-Scale.start)*255/Scale.sweep
                if !dragging && (value < -14 || value>269) {return}
                if dragging && abs(Double(model.angleValue)-value)>200 {return}
                if !dragging {NSApp.keyWindow?.makeFirstResponder(nil)}
                dragging=true
                model.select(Int(value.rounded()))
            }.onEnded {_ in dragging=false})
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Speed Shift dial")
            .accessibilityValue(String(model.angleValue))
            .accessibilityAdjustableAction { direction in model.select(model.angleValue + (direction == .increment ? 1 : -1)) }
            .help("Drag to adjust Energy Performance Preference. The white tick marks the last verified EPP.")
    }
    var body: some View {
        ZStack(alignment:.topLeading) {
            dial
            Text("TARGET EPP").font(.system(size:10,weight:.bold)).tracking(1.6)
                .foregroundColor(Paint.muted).position(x:179,y:91).allowsHitTesting(false)
            HStack(spacing:2) {
                bump(-1)
                TextField("–",text:Binding(get:{model.text},set:{model.edit($0)}),onEditingChanged:{editing=$0},onCommit:{
                    if let n=model.number {model.select(n);NSApp.keyWindow?.makeFirstResponder(nil)}
                })
                    .textFieldStyle(PlainTextFieldStyle())
                    .multilineTextAlignment(.center)
                    .font(.system(size:60,weight:.semibold,design:.rounded).monospacedDigit())
                    .frame(width:124,height:72)
                    .foregroundColor(model.number==nil ? Paint.orange : Paint.ink)
                    .background(RoundedRectangle(cornerRadius:10).fill(.white.opacity(hover || editing ? 0.055 : 0)))
                    .onHover {hover=$0}
                    .onExitCommand { model.select(model.angleValue);NSApp.keyWindow?.makeFirstResponder(nil) }
                    .accessibilityLabel("Target EPP, 0 to 255")
                    .help("Type any whole number from 0 to 255. Press Return to finish editing.")
                bump(1)
            }.position(x:179,y:135)
            Text(model.dialCaption)
                .font(.system(size:13,weight:.semibold))
                .foregroundColor(model.number==nil ? Paint.orange : Paint.mint)
                .position(x:179,y:182).allowsHitTesting(false)
            Group {
                Text("0").position(x:76,y:231)
                Text("255").position(x:282,y:231)
            }.font(.system(size:12,weight:.medium,design:.rounded).monospacedDigit())
                .foregroundColor(Paint.muted).allowsHitTesting(false)
        }.frame(width:Scale.width,height:Scale.height)
    }
}

struct Preset: View {
    @ObservedObject var model: Dashboard
    let kind:PresetKind
    private var selected:Bool {model.selectedPreset==kind}
    private var n:Int {model.presets[kind]}
    var body: some View {
        Button {
            NSApp.keyWindow?.makeFirstResponder(nil)
            model.selectPreset(kind)
        } label: {
            VStack(spacing:5) {
                HStack(spacing:5) {
                    Image(systemName:kind.symbol).font(.system(size:11,weight:.medium))
                    Text(kind.title).font(.system(size:12,weight:.medium))
                }
                Text(String(n)).font(.system(size:18,weight:.semibold,design:.rounded).monospacedDigit())
                    .foregroundColor(selected ? Paint.mint : Paint.ink)
            }.frame(maxWidth:.infinity).frame(height:62).contentShape(Rectangle())
        }.buttonStyle(InsetButton(selected:selected,radius:12))
            .help("Load EPP \(n) into the dial").accessibilityLabel("\(kind.title), EPP \(n)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
