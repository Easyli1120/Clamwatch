import SwiftUI

struct MetricNumber: View {
    let value: String
    let unit: String
    @ScaledMetric(relativeTo: .largeTitle) private var size = 51.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.55)
            Text(unit).font(.body.weight(.medium)).foregroundStyle(.secondary).fixedSize()
        }
        .lineLimit(1)
    }
}

struct ReadingRefresh: View {
    @ObservedObject var health: WatchHealthStore
    let kind: SignalKind
    @State private var feedback: String?
    @State private var busy = false

    var body: some View {
        let label = busy ? "读取中…" : feedback ?? "刷新读数"
        Button {
            guard !busy else { return }
            busy = true
            Task {
                let previous = health.data.samples(for: kind).last
                await health.refreshReading(kind)
                let latest = health.data.samples(for: kind).last
                if let latest, kind != .hrv || health.hrvStatus == .ready,
                   health.metricReadMessages[kind] == nil {
                    feedback = latest == previous ? "暂无新读数" : "读数已更新"
                } else {
                    feedback = "未读到新记录"
                }
                busy = false
            }
        } label: {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.mini) }
                else { Image(systemName: "arrow.clockwise") }
                Text(label).lineLimit(1).minimumScaleFactor(0.78)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.tint.opacity(0.17), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(label)
        .accessibilityHint("重新读取 Apple 健康中已有的测量")
        .accessibilityIdentifier("refreshReading")
        .task(id: feedback) {
            guard feedback != nil else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            feedback = nil
        }
    }
}

struct SleepDial: View {
    let score: Int?

    var body: some View {
        ZStack {
            Circle().stroke(.tint.opacity(0.17), lineWidth: 6)
            if let score {
                Circle()
                    .trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(.tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(score.map(String.init) ?? "—")
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .padding(6)
        }
        .frame(width: 60, height: 60).padding(3)
    }
}

// A soft highlight follows the tint selected in Settings.
struct MintRibbon: View {
    var body: some View {
        Capsule().fill(.tint).overlay {
            Capsule().fill(LinearGradient(colors: [.black.opacity(0.21), .white.opacity(0.24),
                                                   .black.opacity(0.05), .black.opacity(0.17)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

struct WatchProgress: View {
    let fraction: Double

    var body: some View {
        GeometryReader { size in
            Capsule().fill(.tint.opacity(0.22))
                .overlay(alignment: .leading) {
                    MintRibbon()
                        .frame(width: size.size.width * min(1, max(0, fraction)))
                }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}
