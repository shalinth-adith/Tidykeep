import Foundation

/// The long-running parts of a scan. Each counts its own items.
nonisolated enum ScanUnit: Int, CaseIterable, Sendable {
    /// File sizes of screenshots, videos and Live Photos.
    case sizes
    /// The similar / blurry / accidental photo pass.
    case photos
    case chats, expired, trims
}

/// Thread-safe counters that the scan services tick as they work. `ScanStore` reads them a
/// few times a second, so a service never hops to the main actor to report progress and
/// the percentage keeps moving even when results are slow to arrive.
nonisolated final class ScanProgressTracker: @unchecked Sendable {
    struct Count: Sendable, Equatable {
        var done = 0
        var total = 0
        var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    }

    private let lock = NSLock()
    private var counts = [Count](repeating: Count(), count: ScanUnit.allCases.count)

    func reset() {
        lock.withLock { counts = [Count](repeating: Count(), count: ScanUnit.allCases.count) }
    }

    /// Starts a unit that knows its size up front.
    func begin(_ unit: ScanUnit, total: Int) {
        lock.withLock { counts[unit.rawValue] = Count(done: 0, total: total) }
    }

    /// For units fed by several callers (file sizes).
    func addTotal(_ unit: ScanUnit, _ amount: Int) {
        lock.withLock { counts[unit.rawValue].total += amount }
    }

    func advance(_ unit: ScanUnit, by amount: Int = 1) {
        lock.withLock { counts[unit.rawValue].done += amount }
    }

    /// Marks a unit complete, whether or not it had anything to count.
    func finish(_ unit: ScanUnit) {
        lock.withLock {
            let total = max(counts[unit.rawValue].total, 1)
            counts[unit.rawValue] = Count(done: total, total: total)
        }
    }

    func count(_ unit: ScanUnit) -> Count {
        lock.withLock { counts[unit.rawValue] }
    }
}

/// What the scan is doing right now, for the progress card on Home and Results.
///
/// A scan has a main part (measure files, then check every photo) and extra checks that
/// follow it (chat photos, expired screenshots, videos with dark parts). The main part
/// drives the big percentage; once it is done the results are usable, and the extra checks
/// carry on with a smaller percentage of their own.
nonisolated struct ScanProgress: Equatable, Sendable {
    enum Phase: Sendable, Equatable { case measuring, photos, extras }

    var phase: Phase
    /// The main scan, 0…1. Stays at 1 during the extra checks.
    var fraction: Double
    /// Items done and in total for the current phase of the main scan (0 of 0 if unknown).
    var done: Int
    var total: Int
    /// The extra checks, 0…1.
    var extrasFraction: Double

    var isMainScan: Bool { phase != .extras }
    var percent: Int { Int((fraction * 100).rounded(.down)) }
    var extrasPercent: Int { Int((extrasFraction * 100).rounded(.down)) }

    static let start = ScanProgress(phase: .measuring, fraction: 0, done: 0, total: 0, extrasFraction: 0)

    /// Share of the main bar given to measuring files; the photo pass takes the rest.
    static let measuringShare = 0.12
    /// Rough cost of one item in each extra check, relative to one chat-photo check.
    private static let extraCosts: [(ScanUnit, Double)] = [(.chats, 1), (.expired, 4), (.trims, 25)]

    static func make(phase: Phase, tracker: ScanProgressTracker) -> ScanProgress {
        let sizes = tracker.count(.sizes), photos = tracker.count(.photos)
        switch phase {
        case .measuring:
            return ScanProgress(phase: phase, fraction: measuringShare * sizes.fraction,
                                done: min(sizes.done, sizes.total), total: sizes.total, extrasFraction: 0)
        case .photos:
            return ScanProgress(phase: phase, fraction: measuringShare + (1 - measuringShare) * photos.fraction,
                                done: min(photos.done, photos.total), total: photos.total, extrasFraction: 0)
        case .extras:
            // Each check gets a fixed share of the bar, so one that finishes before the
            // others have counted their items can't push the bar to 100% early.
            var done = 0.0, total = 0.0
            for (unit, cost) in extraCosts {
                done += tracker.count(unit).fraction * cost
                total += cost
            }
            return ScanProgress(phase: phase, fraction: 1, done: 0, total: 0, extrasFraction: done / total)
        }
    }

    /// Never lets a percentage go backwards within one scan.
    func notBelow(_ earlier: ScanProgress?) -> ScanProgress {
        guard let earlier else { return self }
        var copy = self
        copy.fraction = max(fraction, earlier.fraction)
        copy.extrasFraction = max(extrasFraction, earlier.extrasFraction)
        return copy
    }
}
