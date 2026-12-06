import SwiftUI
import QuartzCore

/// The opening animation on every cold launch after onboarding: a squared-up pile of cards
/// fans out into the Tidykeep mark, the check draws itself with a ring of light, the name
/// and tagline rise in, and the screen opens onto Home. About 1.9 seconds; a tap skips it.
///
/// The system launch screen already shows the same tile (`LaunchMark`, the mark with its
/// cards squared up) in the centre of the screen. This view starts as that exact picture,
/// in the same place, so there is no blank moment and no jump: the still logo simply
/// comes to life.
///
/// It lies over Home, which loads underneath. The animation's clock starts only once the
/// first frame is really on screen: on a real iPhone, building Home takes a moment, and a
/// clock started earlier had run most of the way before anything was visible.
struct LaunchView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var markVisible = false
    @State private var spread: CGFloat = 0
    @State private var checkProgress: CGFloat = 0
    @State private var ring = false
    @State private var nameVisible = false
    @State private var taglineVisible = false
    @State private var leaving = false

    private static let exitDuration = 0.32
    /// How long the still logo is held after the app becomes active (see `play`).
    private static let handOverHold = 0.4
    /// Must match the tile drawn into the `LaunchMark` image.
    private static let markSize: CGFloat = 132

    var body: some View {
        ZStack {
            // Starts as the plain canvas of the system launch screen, so the hand-over is
            // invisible, then takes on Home's glow.
            Color.tidykeep.canvas.ignoresSafeArea()
            TidykeepBackground().opacity(markVisible ? 1 : 0)

            // Dead centre of the screen, like the launch screen's image. The name and
            // tagline hang below it without moving it.
            TidykeepMarkTile(size: Self.markSize, spread: spread, checkProgress: checkProgress)
                .background {
                    // A ring of light that leaves the mark as the check lands.
                    RoundedRectangle(cornerRadius: Self.markSize * 0.24, style: .continuous)
                        .stroke(Color.tidykeep.accent.opacity(0.5), lineWidth: 3)
                        .scaleEffect(ring ? 1.7 : 1)
                        .opacity(ring ? 0 : (checkProgress > 0 ? 1 : 0))
                }
                .overlay(alignment: .top) {
                    VStack(spacing: Spacing.xxs) {
                        Text("Tidykeep")
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.tidykeep.inkPrimary)
                            .offset(y: nameVisible || reduceMotion ? 0 : Spacing.s)
                            .opacity(nameVisible ? 1 : 0)
                        Text("Keep what matters")
                            .font(Font.tidykeep.body)
                            .foregroundStyle(Color.tidykeep.inkSecondary)
                            .offset(y: taglineVisible || reduceMotion ? 0 : Spacing.xs)
                            .opacity(taglineVisible ? 1 : 0)
                    }
                    .fixedSize()
                    .offset(y: Self.markSize + Spacing.l)
                }
                .scaleEffect(leaving && !reduceMotion ? 1.12 : 1)
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { leave() }
        // Decoration only: VoiceOver goes straight to Home.
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        // Two screen refreshes: this view is drawn.
        await FrameClock.wait(frames: 2)
        do {
            // iOS keeps its launch screen over the app while the icon zooms open, about a
            // third of a second after the first frame is ready. Anything animated in that
            // time is never seen, so hold the still logo (identical to the launch screen)
            // until the app is really in front.
            // Asked from UIKit: a view's copy of `scenePhase` doesn't update inside a task.
            // Capped, so a launch into the background can't wait forever.
            var waited = 0
            while UIApplication.shared.applicationState != .active, waited < 100 {
                try await Task.sleep(for: .milliseconds(30))
                waited += 1
            }
            try await Task.sleep(for: .seconds(Self.handOverHold))
            if reduceMotion {
                // The finished mark, faded in. Nothing moves.
                spread = 1
                checkProgress = 1
                withAnimation(.easeInOut(duration: 0.2)) { markVisible = true; nameVisible = true; taglineVisible = true }
                try await Task.sleep(for: .seconds(0.9))
            } else {
                withAnimation(.easeOut(duration: 0.3)) { markVisible = true }
                try await Task.sleep(for: .seconds(0.2))
                withAnimation(.spring(response: 0.5, dampingFraction: 0.58)) { spread = 1 }
                try await Task.sleep(for: .seconds(0.32))
                withAnimation(.easeOut(duration: 0.28)) { checkProgress = 1 }
                withAnimation(.easeOut(duration: 0.7).delay(0.12)) { ring = true }
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                withAnimation(Motion.standard.delay(0.05)) { nameVisible = true }
                withAnimation(Motion.standard.delay(0.2)) { taglineVisible = true }
                try await Task.sleep(for: .seconds(0.95))
            }
            leave()
        } catch {} // Cancelled: the view is already gone.
    }

    private func leave() {
        guard !leaving else { return }
        withAnimation(.easeIn(duration: Self.exitDuration)) { leaving = true } completion: { onFinish() }
    }
}

/// Waits for real screen refreshes. A display link only fires once the main thread is
/// free to draw, so this returns after the view is actually visible, however long the
/// first layout took.
@MainActor
private final class FrameClock: NSObject {
    private var remaining: Int
    private var continuation: CheckedContinuation<Void, Never>?
    private var link: CADisplayLink?

    private init(frames: Int) { remaining = frames }

    static func wait(frames: Int) async {
        let clock = FrameClock(frames: frames)
        await withCheckedContinuation { continuation in
            clock.continuation = continuation
            let link = CADisplayLink(target: clock, selector: #selector(tick))
            clock.link = link
            link.add(to: .main, forMode: .common)
        }
    }

    @objc private func tick() {
        remaining -= 1
        guard remaining <= 0 else { return }
        link?.invalidate()
        link = nil
        continuation?.resume()
        continuation = nil
    }
}

#Preview {
    LaunchView {}
}
