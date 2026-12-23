import ActivityCore
import Charts
import SwiftUI

/// "54.76 GB" with the number large and the unit small, like the rest of macOS dashboards.
struct BigNumber: View {
    let text: String
    var size: CGFloat = 28

    var body: some View {
        let parts = Format.split(text)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(parts.value)
                .appFont(size: size, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .contentTransition(.numericText())
            if !parts.unit.isEmpty {
                Text(parts.unit)
                    .appFont(size: size * 0.5, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// A small curve without axes, drawn as a plain path: Swift Charts would rebuild scales and marks on every sample.
struct Sparkline: View {
    let values: [Double]
    var tint: Color = .accentColor
    var maxValue: Double?
    /// Samples the full width stands for; a shorter series is drawn at the right, so curves share one time axis.
    var slots: Int?

    var body: some View {
        let total = max(slots ?? values.count, values.count)
        let step = max(1, Int((Double(total) / 150).rounded(.up)))
        let points = Self.reduced(values, step: step), domain = domain, width = max(2, (total + step - 1) / step)
        ZStack {
            // Filled down to the bottom of the visible scale, not to zero, so zoomed-in series keep their shape.
            SparklineShape(values: points, slots: width, domain: domain, closed: true).fill(tint.opacity(0.18).gradient)
            SparklineShape(values: points, slots: width, domain: domain, closed: false)
                .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)      // the figure next to it says the same
    }

    /// Each point keeps its bucket's maximum, so short spikes stay visible. Buckets are aligned to the newest sample.
    static func reduced(_ values: [Double], step: Int) -> [Double] {
        guard step > 1 else { return values }
        return stride(from: values.count, to: 0, by: -step).map { end in values[max(0, end - step)..<end].max() ?? 0 }.reversed()
    }

    /// Fixed scales (percentages) start at 0; free scales hug the data so flat series stay readable.
    private var domain: ClosedRange<Double> {
        if let maxValue { return 0...max(maxValue, 0.000_1) }
        let high = values.max() ?? 1
        let low = values.min() ?? 0
        let pad = max((high - low) * 0.2, high * 0.05, 0.000_1)
        return max(0, low - pad)...(high + pad)
    }
}

private struct SparklineShape: Shape {
    let values: [Double]
    let slots: Int
    let domain: ClosedRange<Double>
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        guard values.count > 1 else { return Path() }
        let span = domain.upperBound - domain.lowerBound
        let dx = rect.width / CGFloat(max(slots, values.count) - 1)
        let points = values.enumerated().map { i, v in
            CGPoint(x: rect.maxX - CGFloat(values.count - 1 - i) * dx, y: rect.maxY - CGFloat(min(1, max(0, (v - domain.lowerBound) / span))) * rect.height)
        }
        // Monotone cubic: a smooth line that never overshoots its samples.
        let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / dx }
        let tangents = points.indices.map { i -> CGFloat in
            guard i > 0, i < slopes.count else { return i == 0 ? slopes[0] : slopes[slopes.count - 1] }
            let a = slopes[i - 1], b = slopes[i]
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        var path = Path()
        path.move(to: points[0])
        for i in 1..<points.count {
            path.addCurve(to: points[i],
                          control1: CGPoint(x: points[i - 1].x + dx / 3, y: points[i - 1].y + tangents[i - 1] * dx / 3),
                          control2: CGPoint(x: points[i].x - dx / 3, y: points[i].y - tangents[i] * dx / 3))
        }
        if closed {
            path.addLine(to: CGPoint(x: points[points.count - 1].x, y: rect.maxY))
            path.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

struct UsageBar: View {
    let fraction: Double
    var tint: Color = .accentColor

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(tint.gradient)
                    .frame(width: max(2, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)      // the figure next to it says the same
        // No implicit animation: with one bar per app row, every sample kept the whole window redrawing at the
        // display's refresh rate for half a second, mostly for movements smaller than a pixel.
    }
}

/// A labelled figure in a card: "Reading 22 kB/s".
struct StatLine: View {
    let label: String
    let value: String
    var tint: Color?

    var body: some View {
        HStack {
            if let tint { Circle().fill(tint).frame(width: 7, height: 7) }
            // Labels are written as English literals and looked up in the string catalog at runtime.
            Text(LocalizedStringKey(label)).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .appFont(.callout)
        .accessibilityElement(children: .combine)
    }
}

extension Color {
    /// Cards lie above the page: white on the light window, a lighter step on the dark one.
    static let cardFill = Color(nsColor: NSColor(name: "cardFill") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.055) : NSColor(white: 1, alpha: 0.75)
    })
}

/// The top of a metric page: the figures and their chart in one card, always the same height.
struct MetricHero<Figures: View, Graph: View>: View {
    @Environment(\.density) private var density
    @Environment(\.uiScale) private var uiScale
    @ViewBuilder var figures: Figures
    @ViewBuilder var graph: Graph

    var body: some View {
        Card {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: density.space(24)) {
                    VStack(alignment: .leading, spacing: density.cardLines) { figures }.frame(width: 250 * uiScale)
                    VStack(alignment: .leading, spacing: density.cardLines) { graph }
                        .frame(minWidth: 230, idealWidth: 230, maxWidth: .infinity, maxHeight: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
                // Large text in a small window: the chart goes below instead of shrinking to a sliver.
                VStack(alignment: .leading, spacing: density.cardLines) { figures; graph }
            }
        }
    }
}

struct Card<Content: View>: View {
    @Environment(\.density) private var density
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: density.cardLines) { content }
            .padding(density.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.5)))
    }
}

struct CardHeader: View {
    let title: String
    let systemImage: String
    var tint: Color = .secondary
    var trailing: String?
    /// Longer explanation behind an ⓘ; defaults to the entry for this title in `CardInfo`.
    var info: String?

    var body: some View {
        HStack(spacing: 6) {
            // Color belongs to the data and the symbol; a colored title on every card made them all shout.
            Label { Text(LocalizedStringKey(title)) } icon: { Image(systemName: systemImage).foregroundStyle(tint) }
                .appFont(.headline)
                .accessibilityAddTraits(.isHeader)
            if let text = info ?? CardInfo.text(for: title) { InfoButton(text: text).appFont(.callout) }
            Spacer()
            if let trailing {
                Text(LocalizedStringKey(trailing)).appFont(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct AppIconView: View {
    let app: AppGroup
    var size: CGFloat = 22

    var body: some View {
        Image(nsImage: IconCache.icon(for: app))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// A multi-series live chart used on every metric page.
struct LiveChart: View {
    struct Line: Identifiable {
        let name: String
        let values: [Double]
        let color: Color
        var id: String { name }
    }

    let lines: [Line]
    var format: (Double) -> String
    var maxValue: Double?
    var interval: TimeInterval
    /// Grid lines at quarters of `maxValue`: memory comes in powers of two, where round decimal steps read "9.31 GB".
    var quarters = false
    @Environment(\.uiScale) private var scale
    @AppStorage("chartMinutes") private var minutes = 10

    /// The chosen time range, averaged down to at most 300 points so an hour draws as fast as ten minutes.
    private var shown: (lines: [Line], interval: TimeInterval) {
        let wanted = max(2, Int(Double(minutes) * 60 / max(interval, 0.1)))
        let step = max(1, Int((Double(wanted) / 300).rounded(.up)))
        let trimmed = lines.map { line -> Line in
            let recent = Array(line.values.suffix(wanted))
            guard step > 1 else { return Line(name: line.name, values: recent, color: line.color) }
            let buckets = stride(from: 0, to: recent.count, by: step).map { start -> Double in
                let bucket = recent[start..<min(start + step, recent.count)]
                return bucket.reduce(0, +) / Double(bucket.count)
            }
            return Line(name: line.name, values: buckets, color: line.color)
        }
        return (trimmed, interval * Double(step))
    }

    var body: some View {
        let (lines, interval) = shown
        Chart {
            ForEach(lines) { line in
                ForEach(Array(line.values.enumerated()), id: \.offset) { point in
                    LineMark(
                        x: .value("Seconds ago", -Double(line.values.count - 1 - point.offset) * interval),
                        y: .value(line.name, point.element),
                        series: .value("Series", line.name)
                    )
                    .foregroundStyle(line.color)
                    .interpolationMethod(.monotone)
                    if lines.count == 1 {
                        AreaMark(
                            x: .value("Seconds ago", -Double(line.values.count - 1 - point.offset) * interval),
                            y: .value(line.name, point.element)
                        )
                        .foregroundStyle(line.color.opacity(0.15).gradient)
                        .interpolationMethod(.monotone)
                    }
                }
            }
        }
        .chartYScale(domain: 0...max(maxValue ?? (lines.flatMap(\.values).max() ?? 1) * 1.1, 0.000_1))
        .chartYAxis {
            AxisMarks(position: .trailing, values: yValues) { value in
                AxisGridLine()
                AxisValueLabel { if let v = value.as(Double.self) { axisText(Text(format(v))) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        axisText(Text(v == 0 ? "now" : (abs(v) < 120 ? "\(Int(-v))s" : "\(Int(-v / 60))m")))
                    }
                }
            }
        }
        .chartLegend(lines.count > 1 ? .visible : .hidden)
        .chartForegroundStyleScale(domain: lines.map(\.name), range: lines.map(\.color))
        // One sentence instead of up to 300 separate points for VoiceOver.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.map(\.name).joined(separator: ", "))
        .accessibilityValue(lines.map { line in
            String(localized: "\(line.name) now \(format(line.values.last ?? 0)), highest \(format(line.values.max() ?? 0))")
        }.joined(separator: ". "))
    }

    private var yValues: AxisMarkValues {
        guard quarters, let maxValue else { return .automatic(desiredCount: 4) }
        return .stride(by: maxValue / 4)
    }

    /// Axis labels keep the Charts default at Standard and follow the text size otherwise.
    private func axisText(_ text: Text) -> Text {
        scale == 1 ? text : text.font(.system(size: AppFont.pointSize(.caption2) * scale))
    }
}
