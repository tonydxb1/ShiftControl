import SwiftUI

// SwiftUI continuous hover requires Ventura. An in-view tracking area also
// provides the x coordinate on Big Sur and Monterey, without global event hooks.
private struct ChartPointer: NSViewRepresentable {
    let update: (CGFloat?) -> Void
    final class TrackingView: NSView {
        var update: ((CGFloat?) -> Void)?
        override func mouseMoved(with event: NSEvent) {
            update?(convert(event.locationInWindow, from: nil).x)
        }
        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseExited(with event: NSEvent) { update?(nil) }
    }
    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow],
                                            owner: view, userInfo: nil))
        return view
    }
    func updateNSView(_ view: TrackingView, context: Context) { view.update = update }
}

struct Trend: View {
    let metric: Metric
    let history: History

    @State private var hoveredTime: TimeInterval?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { metric == .frequency ? Paint.mint : Paint.orange }
    private var proximity:Bool { metric == .temperature && history.proximity }
    private var title:String { proximity ? "CPU proximity" : metric.title }
    private var symbol: String {
        if metric == .frequency { return "waveform.path.ecg" }
        if #available(macOS 13, *) { return "thermometer.medium" }
        return "thermometer"
    }
    private var display: String {
        guard let latest = history.samples.last, let value = metric.value(latest) else { return "—" }
        return metric.format(value)
    }

    private var context: String {
        if !SystemInfo.intelMacBookPro { return "Intel MacBook Pro required" }
        if history.mean(metric) == nil {
            if history.samples.count < 2 { return "Sampling…" }
            return metric == .frequency ? "CPU counters unavailable" : "CPU sensor unavailable"
        }
        if let event = history.visibleEvents.last {
            if let (prior, next) = history.comparison(metric) {
                return "\(event.title)  ·  \(metric.format(prior)) → \(metric.format(next)) \(metric.unit)"
            }
            return "\(event.title)  ·  \(max(0, Int(history.now - event.time)))s ago"
        }
        if let avg = history.mean(metric) { return "Avg \(metric.format(avg)) \(metric.unit)" }
        return "—"
    }

    private var tip: String {
        let source:String
        if metric == .frequency {
            source="Active-time average across CPU threads reporting Intel APERF and MPERF counters."
        } else if proximity {
            source="AppleSMC TC0P measures near the CPU. It can be cooler than the CPU die."
        } else {
            source="AppleSMC CPU temperature in °C. Uses the package or die sensor when available, otherwise the hottest reported CPU core."
        }
        return source + " Hover over the chart to inspect a reading. The dashed line marks a setting change. The arrow compares up to 10 seconds of samples before and after the last change."
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(color)
                .frame(width: 19)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Paint.ink)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(display)
                    .font(.system(size: 25, weight: .semibold, design: .rounded).monospacedDigit())
                    .tracking(-0.4)
                    .foregroundColor(color)
                Text(metric.unit)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Paint.muted)
            }
        }
        .help(tip)
    }

    // Use the same time and value transforms for the trace, event markers and cursor.
    private struct Scale {
        let rect: CGRect
        let now: TimeInterval
        let span: TimeInterval
        let range: ClosedRange<Double>

        func x(_ time: TimeInterval) -> CGFloat {
            rect.maxX - rect.width * (now - time) / span
        }

        func point(_ time: TimeInterval, _ value: Double) -> CGPoint {
            let fraction = (range.upperBound - value) / (range.upperBound - range.lowerBound)
            return CGPoint(x: x(time), y: rect.minY + rect.height * fraction)
        }

        func time(at x: CGFloat) -> TimeInterval {
            now - span * min(1, max(0, (rect.maxX - x) / rect.width))
        }
    }

    private func traces(_ scale: Scale) -> some View {
        let rect = scale.rect
        var grid = Path()
        for y in [rect.minY, rect.midY, rect.maxY] {
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        for i in 1...3 {
            let x = rect.minX + rect.width * CGFloat(i) / 4
            grid.move(to: CGPoint(x: x, y: rect.minY))
            grid.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        func dot(_ p: CGPoint, _ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }

        var line = Path()
        var start: CGPoint?
        var last: CGPoint?
        var previousTime: TimeInterval?
        var cursor: CGPoint?
        var strokes = Path(), areas = Path(), singles = Path()

        func finishSegment() {
            guard let start, let last else { return }
            if start == last {
                singles.addPath(dot(start, 1.6))
                return
            }
            strokes.addPath(line)
            var fill = line
            fill.addLine(to: CGPoint(x: last.x, y: rect.maxY))
            fill.addLine(to: CGPoint(x: start.x, y: rect.maxY))
            fill.closeSubpath()
            areas.addPath(fill)
        }

        // A missing sensor reading or a missed poll breaks the trace.
        for sample in history.samples {
            let value = metric.value(sample)
            if value == nil || sample.time - (previousTime ?? sample.time) > 1.5 {
                finishSegment()
                line = Path()
                start = nil
                last = nil
            }
            guard let value else { continue }
            let point = scale.point(sample.time, value)
            if start == nil {
                start = point
                line.move(to: point)
            } else {
                line.addLine(to: point)
            }
            last = point
            previousTime = sample.time
            if hoveredTime == sample.time { cursor = point }
        }
        finishSegment()

        var markers = Path(), dots = Path()
        for event in history.visibleEvents {
            let x = scale.x(event.time)
            let top = CGPoint(x: x, y: rect.minY)
            markers.move(to: top)
            markers.addLine(to: CGPoint(x: x, y: rect.maxY))
            dots.addPath(dot(top, 2.4))
        }
        return ZStack {
            grid.stroke(Paint.muted.opacity(0.35), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.4, 3.6]))
            areas.fill(LinearGradient(colors: [color.opacity(0.26), color.opacity(0.015)], startPoint: .top, endPoint: .bottom))
            strokes.stroke(color, style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
            singles.fill(color)
            markers.stroke(Paint.ink.opacity(0.72), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            dots.fill(Paint.ink)
            if let last {
                dot(last, 6).fill(color.opacity(0.17))
                dot(last, 2.9).fill(color)
            }
            if let cursor {
                Path { rule in
                    rule.move(to: CGPoint(x: cursor.x, y: rect.minY))
                    rule.addLine(to: CGPoint(x: cursor.x, y: rect.maxY))
                }.stroke(color.opacity(0.6), lineWidth: 1)
                dot(cursor, 3.7).fill(Paint.ink)
                dot(cursor, 2.4).fill(color)
            }
        }
    }

    private var plot: some View {
        let limits = metric.scale(history.samples)
        let hasReadings = history.samples.contains { metric.value($0) != nil }
        return HStack(spacing: 4) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(metric.tick(limits.upperBound))
                Spacer()
                Text(metric.tick(limits.lowerBound))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundColor(Paint.muted)
            .frame(width: 21, alignment: .trailing)
            .opacity(hasReadings ? 1 : 0)

            GeometryReader { proxy in
                let rect = CGRect(origin: .zero, size: proxy.size).insetBy(dx: 6, dy: 6)
                let scale = Scale(rect: rect, now: history.now, span: history.span, range: limits)
                traces(scale)
                    .overlay(ChartPointer { x in
                        guard let x else {
                            hoveredTime = nil
                            return
                        }
                        let time = scale.time(at: x)
                        let nearest = history.samples.min { abs($0.time - time) < abs($1.time - time) }
                        let hit = nearest.flatMap { sample in
                            abs(sample.time - time) <= 0.6 && metric.value(sample) != nil ? sample.time : nil
                        }
                        if hoveredTime != hit { hoveredTime = hit }
                    })
            }
        }
        .frame(height: 68)
    }

    private var readout: String? {
        guard let hoveredTime, let sample = history.samples.first(where: { $0.time == hoveredTime }),
              let value = metric.value(sample) else { return nil }
        let age = Int((history.now - sample.time).rounded())
        let when = age == 0 ? "Now" : "\(age)s ago"
        return "\(when)  ·  \(metric.format(value)) \(metric.unit)"
    }

    private var caption: some View {
        let inspected = readout
        return ZStack {
            HStack {
                Text("\(Int(history.span))s ago")
                Spacer()
                Text("Now")
            }
            ZStack {
                Text(context).opacity(inspected == nil ? 1 : 0)
                if let inspected { Text(inspected).foregroundColor(color) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.86)
            .padding(.horizontal, 49)
            .animation(reduceMotion ? nil : .timingCurve(0.22, 0.75, 0.24, 1, duration: 0.15),
                       value: inspected != nil)
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundColor(Paint.muted)
    }

    var body: some View {
        VStack(spacing: 6) {
            header
            plot
            caption
        }
        .padding(.horizontal, 18)
        .frame(height: 144)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(display) \(metric.unit), \(context), last \(Int(history.span)) seconds")
        .accessibilityHint(tip)
    }
}
