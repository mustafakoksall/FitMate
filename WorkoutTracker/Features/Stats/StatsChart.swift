import Charts
import SwiftUI

/// How a chart turns stored metric values into what the user sees. The points
/// themselves stay metric (FR-SE-1).
struct StatsValueStyle {
    /// The number plotted, in the user's units. Nil leaves the point out.
    var plotted: (Double) -> Double?
    /// A value with its unit, for labels.
    var text: (Double) -> String
    /// A mark on the value axis, from a plotted number.
    var axisText: (Double) -> String
    /// Times such as min/km: marks land on round times, and faster is higher.
    var isPace = false
}

/// The highlighted all-time record (FR-ST-1).
struct StatsRecord {
    /// The point it belongs to, highlighted when it is in view.
    var pointID: UUID?
    var value: Double
}

/// One line over time with a single value axis. Touching or pointing at it
/// shows the nearest point's date and value.
struct StatsChart: View {
    /// The points in the chosen range, oldest first, in metric units.
    var points: [StatsPoint]
    var timeSpan: ClosedRange<Date>
    var style: StatsValueStyle
    var color: Color
    var record: StatsRecord?

    @Environment(\.locale) private var locale
    @State private var selectedDate: Date?

    /// A point ready to draw.
    private struct Plotted: Identifiable {
        var point: StatsPoint
        var y: Double
        var id: UUID { point.id }
        var date: Date { point.date }
    }

    var body: some View {
        let plotted = points.compactMap { point in style.plotted(point.value).map { Plotted(point: point, y: $0) } }
        if plotted.isEmpty {
            Text("No data in this period.")
                .foregroundStyle(.secondaryText)
                .frame(maxWidth: .infinity, minHeight: Self.height)
        } else {
            chart(plotted)
        }
    }

    static let height: CGFloat = 220
    /// With more points than this, a dot on each would hide the line.
    private static let maxDots = 60
    /// Solid, so the dashed PR line is the only dashed one.
    private static let gridStroke = StrokeStyle(lineWidth: 0.5)

    private func chart(_ plotted: [Plotted]) -> some View {
        let recordY = record.flatMap { style.plotted($0.value) }
        let recordPoint = plotted.first { $0.id == record?.pointID }
        let domain = StatsScale.domain(for: plotted.map(\.y) + [recordY].compactMap { $0 })
        let selected = selectedDate.flatMap { date in
            plotted.min { abs($0.point.date.timeIntervalSince(date)) < abs($1.point.date.timeIntervalSince(date)) }
        }
        return Chart {
            // One plot for the whole line instead of one mark per point: with
            // years of data that opens many times faster (NFR-4).
            LinePlot(plotted, x: .value("Date", \.date), y: .value("Value", \.y))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

            // A point with no neighbours draws no line, so few points always get dots.
            if plotted.count <= Self.maxDots {
                PointPlot(
                    plotted.filter { !$0.point.isRoughEstimate && $0.id != recordPoint?.id },
                    x: .value("Date", \.date), y: .value("Value", \.y)
                )
                .foregroundStyle(color)
                .symbolSize(40)
                .accessibilityHidden(true)
            }

            // CALC-1: rough estimates always keep their own marker, an open diamond.
            PointPlot(plotted.filter(\.point.isRoughEstimate), x: .value("Date", \.date), y: .value("Value", \.y))
                .foregroundStyle(color)
                .symbol(.diamond.strokeBorder(lineWidth: 1.5))
                .symbolSize(60)
                .accessibilityHidden(true)

            if let record, let recordY {
                if let recordPoint {
                    PointMark(x: .value("Date", recordPoint.point.date), y: .value("Value", recordPoint.y))
                        .symbol { RecordMarker(color: color) }
                        .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                            if selected == nil { recordLabel(record) }
                        }
                        .accessibilityHidden(true)
                } else {
                    // Set before this period: a line at its height instead.
                    RuleMark(y: .value("PR", recordY))
                        .foregroundStyle(Color.secondaryText)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .annotation(position: .top, alignment: .leading, spacing: 2) { recordLabel(record) }
                }
            }

            if let selected {
                RuleMark(x: .value("Date", selected.point.date))
                    .foregroundStyle(Color.secondaryText)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        selectionLabel(selected.point)
                    }
                    .accessibilityHidden(true)
                dot(selected)
            }
        }
        .chartXScale(domain: timeSpan)
        .chartYScale(domain: style.isPace ? [domain.upperBound, domain.lowerBound] : [domain.lowerBound, domain.upperBound])
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: Self.gridStroke)
                if let date = value.as(Date.self), hasRoomForLabel(at: date) {
                    AxisValueLabel(format: dateFormat)
                        .foregroundStyle(Color.secondaryText)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: axisValues(domain)) { value in
                AxisGridLine(stroke: Self.gridStroke)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: style.axisText(number)).foregroundStyle(Color.secondaryText)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartLegend(.hidden)
        .frame(height: Self.height)
    }

    private func dot(_ item: Plotted) -> some ChartContent {
        PointMark(x: .value("Date", item.point.date), y: .value("Value", item.y))
            .foregroundStyle(color)
            .symbolSize(40)
            .accessibilityHidden(true)
    }

    private func axisValues(_ domain: ClosedRange<Double>) -> AxisMarkValues {
        style.isPace
            ? .stride(by: StatsScale.paceStep(for: domain))
            : .automatic(desiredCount: 5)
    }

    /// A label starts at its grid line, so one close to the right edge would be cut off.
    private func hasRoomForLabel(at date: Date) -> Bool {
        let whole = timeSpan.upperBound.timeIntervalSince(timeSpan.lowerBound)
        return timeSpan.upperBound.timeIntervalSince(date) > whole * 0.13
    }

    /// Days for short periods, months for a year, years for a long history.
    private var dateFormat: Date.FormatStyle {
        let days = timeSpan.upperBound.timeIntervalSince(timeSpan.lowerBound) / 86_400
        let format = Date.FormatStyle(locale: locale)
        if days <= 100 { return format.day().month(.abbreviated) }
        if days <= 730 { return format.month(.abbreviated).year(.twoDigits) }
        return format.year()
    }

    /// "85 kg", or "112 kg, rough estimate" (CALC-1).
    private func valueText(_ point: StatsPoint) -> String {
        let value = style.text(point.value)
        return point.isRoughEstimate ? String(localized: "\(value), rough estimate", in: locale) : value
    }

    private func recordLabel(_ record: StatsRecord) -> some View {
        Text("PR \(style.text(record.value))")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.primary)
    }

    private func selectionLabel(_ point: StatsPoint) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: valueText(point))
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.primary)
            Text(point.date, format: .dateTime.day().month().year())
                .font(.caption)
                .foregroundStyle(Color.secondaryText)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.background, in: .rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary) }
    }
}

/// The PR's point: larger than the others, with a ring so it stands off the line.
struct RecordMarker: View {
    var color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 13, height: 13)
            .padding(2)
            .background(.background, in: .circle)
    }
}

/// An e1RM from 13 to 20 reps (CALC-1): an open diamond, told apart by its shape (NFR-9).
struct RoughEstimateMarker: View {
    var color: Color

    var body: some View {
        Rectangle()
            .fill(.background)
            .strokeBorder(color, lineWidth: 1.5)
            .frame(width: 7, height: 7)
            .rotationEffect(.degrees(45))
    }
}
