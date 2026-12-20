import Charts
import SwiftUI

// MARK: - Change pill

struct ChangePill: View {
    let text: String
    let value: Double

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 7)
            .frame(minWidth: 74, minHeight: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(fill)
            )
    }

    private var fill: Color {
        if value > 0.000001 { return .gain }
        if value < -0.000001 { return .loss }
        return Color.gray.opacity(0.55)
    }
}

// MARK: - Sparkline

/// Small intraday line with a dashed previous-close line, like the Stocks app.
struct SparklineView: View {
    let points: [PricePoint]
    let baseline: Double?
    var sessionDuration: TimeInterval? = nil
    var lineWidth: CGFloat = 1.4
    var showsArea = false

    var body: some View {
        if points.count < 2 {
            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(height: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let color = Color.trend(trend)
            let yDomain = self.yDomain
            Chart {
                if let baseline {
                    RuleMark(y: .value("Previous close", baseline))
                        .lineStyle(StrokeStyle(lineWidth: 0.7, dash: [2, 2]))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                }
                ForEach(points) { point in
                    if showsArea {
                        AreaMark(
                            x: .value("Time", point.date),
                            yStart: .value("Floor", yDomain.lowerBound),
                            yEnd: .value("Price", point.close)
                        )
                        .foregroundStyle(
                            LinearGradient(colors: [color.opacity(0.28), color.opacity(0.0)], startPoint: .top, endPoint: .bottom)
                        )
                    }
                    LineMark(x: .value("Time", point.date), y: .value("Price", point.close))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartYScale(domain: yDomain)
            .chartXScale(domain: xDomain)
        }
    }

    private var trend: Double {
        guard let last = points.last?.close else { return 0 }
        return last - (baseline ?? points.first?.close ?? last)
    }

    private var yDomain: ClosedRange<Double> {
        var values = points.map(\.close)
        if let baseline { values.append(baseline) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = max((high - low) * 0.08, abs(high) * 0.0005, 0.0001)
        return (low - pad)...(high + pad)
    }

    private var xDomain: ClosedRange<Date> {
        let start = points.first?.date ?? Date()
        var end = points.last?.date ?? start
        if let sessionDuration { end = max(end, start.addingTimeInterval(sessionDuration)) }
        if end <= start { end = start.addingTimeInterval(60) }
        return start...end
    }
}

// MARK: - Market badge

struct MarketBadge: View {
    let state: MarketState

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(dot).frame(width: 6, height: 6)
            Text(state.label).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }

    private var dot: Color {
        switch state {
        case .regular: return .gain
        case .pre, .post: return .orange
        case .closed: return Color.secondary
        }
    }
}

// MARK: - Buttons

/// Borderless icon button with a soft hover background.
struct ToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration)
    }

    private struct HoverBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : (hovering ? 0.08 : 0)))
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Page header

struct NavHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    let onBack: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 14, height: 16)
            }
            .buttonStyle(ToolbarButtonStyle())
            .help("Back")

            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 14, weight: .semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}

extension NavHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, onBack: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, onBack: onBack, trailing: { EmptyView() })
    }
}

// MARK: - Cards and stats

struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }
}

struct StatView: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
