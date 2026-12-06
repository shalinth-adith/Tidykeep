import SwiftUI

/// Live scan progress for Home and Results: one big percentage for the main scan, what is
/// being checked right now with real counts, and a line that tells the user it is safe to
/// wait. Once the main scan is done it shrinks to a quiet row for the extra checks.
struct ScanProgressCard: View {
    let progress: ScanProgress
    /// What the scan has found so far, if anything.
    var foundBytes: Int64 = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if progress.isMainScan { main } else { extras }
        }
        .card(radius: Radius.sheet, padding: Spacing.m)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: progress.isMainScan)
        .accessibilityElement(children: .combine)
    }

    // MARK: Main scan

    private var main: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .center, spacing: Spacing.s) {
                ScanPulse()
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Scanning your iPhone")
                        .font(Font.tidykeep.headline)
                        .foregroundStyle(Color.tidykeep.inkPrimary)
                    stageLine
                        .font(Font.tidykeep.caption)
                        .foregroundStyle(Color.tidykeep.inkSecondary)
                        .monospacedDigit()
                        // Always two lines tall, so the card doesn't jump as the wording changes.
                        .lineLimit(2, reservesSpace: true)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: Spacing.xs)
                Text("\(progress.percent)%")
                    .font(Font.tidykeep.heroNumber)
                    .foregroundStyle(Color.tidykeep.accent)
                    .contentTransition(.numericText(value: Double(progress.percent)))
                    .animation(Motion.respecting(reduceMotion, Motion.standard), value: progress.percent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            ScanProgressBar(fraction: progress.fraction)
            // Always there, so the card doesn't grow when the first find arrives.
            Label {
                if foundBytes > 0 { Text("Found so far: \(ByteFormatter.string(foundBytes))") }
                else { Text("Looking for things to clean…") }
            } icon: {
                Image(systemName: "sparkles")
            }
            .font(Font.tidykeep.metric)
            .foregroundStyle(Color.tidykeep.accentDeep)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            ScanTips()
        }
    }

    private var stageLine: Text {
        switch progress.phase {
        case .measuring where progress.total == 0:
            Text("Getting ready…")
        case .measuring:
            Text("Measuring videos and screenshots · \(progress.done.formatted()) of \(progress.total.formatted())")
        case .photos where progress.total == 0:
            Text("Checking photos…")
        case .photos:
            Text("Checking photos · \(progress.done.formatted()) of \(progress.total.formatted())")
        case .extras:
            Text("Finishing up…")
        }
    }

    // MARK: Extra checks

    private var extras: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .top, spacing: Spacing.s) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.tidykeep.success)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Your results are ready")
                        .font(Font.tidykeep.headline)
                        .foregroundStyle(Color.tidykeep.inkPrimary)
                    Text("Still checking videos and screenshots · \(progress.extrasPercent)%. You can start cleaning now.")
                        .font(Font.tidykeep.caption)
                        .foregroundStyle(Color.tidykeep.inkSecondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ScanProgressBar(fraction: progress.extrasFraction, height: 6)
        }
    }
}

/// A rounded bar with a light that sweeps across the filled part, so it reads as alive
/// even when the number is between two steps.
struct ScanProgressBar: View {
    let fraction: Double
    var height: CGFloat = 10

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweep = false

    var body: some View {
        GeometryReader { geo in
            // A sliver is always filled, so the bar never looks empty or broken at 0%.
            let width = max(height, geo.size.width * min(max(fraction, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.tidykeep.accentSoft)
                Capsule()
                    .fill(LinearGradient(colors: [Color.tidykeep.accent, Color.tidykeep.accentDeep],
                                         startPoint: .leading, endPoint: .trailing))
                    .overlay {
                        if !reduceMotion {
                            LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 70)
                                .offset(x: sweep ? width / 2 + 40 : -width / 2 - 40)
                        }
                    }
                    .clipShape(Capsule())
                    .frame(width: width)
                    .animation(Motion.respecting(reduceMotion, Motion.gentle), value: width)
            }
        }
        .frame(height: height)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { sweep = true }
        }
        .accessibilityHidden(true)
    }
}

/// The app mark's sparkle on a tile with a ring that breathes while the scan runs.
private struct ScanPulse: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.tidykeep.accent.opacity(0.35), lineWidth: 2)
                .scaleEffect(pulsing ? 1.35 : 1)
                .opacity(pulsing ? 0 : 1)
            Circle().fill(Color.tidykeep.accentSoft)
            Image(systemName: "sparkle.magnifyingglass")
                .font(Font.tidykeep.headline)
                .foregroundStyle(Color.tidykeep.accent)
        }
        .frame(width: Layout.minTouchTarget, height: Layout.minTouchTarget)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulsing = true }
        }
        .accessibilityHidden(true)
    }
}

/// One reassuring line at a time, changing every few seconds.
private struct ScanTips: View {
    private static let tips: [LocalizedStringKey] = [
        "Keep Tidykeep open while it scans.",
        "Nothing is deleted while scanning. You choose every item.",
        "Everything is checked on your iPhone. Nothing is uploaded.",
        "The first scan takes the longest. Later scans are much faster.",
    ]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 4.5)) { context in
            let index = Int(context.date.timeIntervalSinceReferenceDate / 4.5) % Self.tips.count
            // Every tip is laid out, only one is visible: the box is always as tall as the
            // longest tip, in any language or text size, and never resizes between tips.
            ZStack(alignment: .topLeading) {
                ForEach(Self.tips.indices, id: \.self) { i in
                    Label {
                        Text(Self.tips[i])
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(i == index ? 1 : 0)
                    .accessibilityHidden(i != index)
                }
            }
            .font(Font.tidykeep.caption)
            .foregroundStyle(Color.tidykeep.inkSecondary)
            .animation(.easeInOut(duration: 0.4), value: index)
        }
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        ScanProgressCard(progress: .start)
        ScanProgressCard(progress: ScanProgress(phase: .photos, fraction: 0.42, done: 1_240, total: 5_300, extrasFraction: 0),
                         foundBytes: 1_200_000_000)
        ScanProgressCard(progress: ScanProgress(phase: .extras, fraction: 1, done: 0, total: 0, extrasFraction: 0.34))
    }
    .padding()
    .tidykeepBackground()
}
