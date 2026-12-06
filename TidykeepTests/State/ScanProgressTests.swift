import Testing
@testable import Tidykeep

@MainActor
struct ScanProgressTests {
    @Test func measuringFillsOnlyItsShareOfTheBar() {
        let tracker = ScanProgressTracker()
        tracker.addTotal(.sizes, 200)
        tracker.advance(.sizes, by: 100)
        let progress = ScanProgress.make(phase: .measuring, tracker: tracker)
        #expect(abs(progress.fraction - ScanProgress.measuringShare / 2) < 0.0001)
        #expect(progress.done == 100 && progress.total == 200)
        #expect(progress.isMainScan)
    }

    @Test func photosCarryTheRestAndReachOneHundred() {
        let tracker = ScanProgressTracker()
        tracker.begin(.photos, total: 1_000)
        #expect(ScanProgress.make(phase: .photos, tracker: tracker).percent == 12)
        tracker.advance(.photos, by: 500)
        #expect(ScanProgress.make(phase: .photos, tracker: tracker).percent == 56)
        tracker.advance(.photos, by: 500)
        #expect(ScanProgress.make(phase: .photos, tracker: tracker).fraction == 1)
    }

    @Test func extraChecksWeighVideosMoreThanChatPhotos() {
        let tracker = ScanProgressTracker()
        tracker.begin(.chats, total: 100)
        tracker.begin(.trims, total: 100)
        tracker.advance(.chats, by: 100) // every chat photo done, no video yet
        let progress = ScanProgress.make(phase: .extras, tracker: tracker)
        #expect(!progress.isMainScan)
        #expect(progress.fraction == 1)
        #expect(progress.extrasFraction < 0.05)
    }

    @Test func oneFinishedExtraCheckDoesNotFillTheBar() {
        let tracker = ScanProgressTracker()
        tracker.finish(.expired) // done before the other two have even counted their items
        let early = ScanProgress.make(phase: .extras, tracker: tracker)
        #expect(early.extrasFraction < 0.2)
        tracker.finish(.chats)
        tracker.finish(.trims) // nothing to check still counts as done
        #expect(ScanProgress.make(phase: .extras, tracker: tracker).extrasFraction == 1)
    }

    @Test func lateTicksFromAnOldScanNeverShowMoreDoneThanTotal() {
        let tracker = ScanProgressTracker()
        tracker.addTotal(.sizes, 10)
        tracker.advance(.sizes, by: 25)
        let progress = ScanProgress.make(phase: .measuring, tracker: tracker)
        #expect(progress.done == 10 && progress.total == 10)
    }

    @Test func percentageNeverGoesBackwards() {
        let earlier = ScanProgress(phase: .measuring, fraction: 0.10, done: 0, total: 0, extrasFraction: 0)
        let later = ScanProgress(phase: .photos, fraction: 0.04, done: 0, total: 0, extrasFraction: 0)
        #expect(later.notBelow(earlier).fraction == 0.10)
    }

    @Test func emptyUnitsCountAsNothingDone() {
        let tracker = ScanProgressTracker()
        #expect(ScanProgress.make(phase: .measuring, tracker: tracker).fraction == 0)
        #expect(ScanProgress.make(phase: .extras, tracker: tracker).extrasFraction == 0)
    }

    @Test func aScanReportsProgressWhileRunningAndClearsItAfter() async {
        let store = Fixtures.scanStore(screenshots: [Fixtures.screenshot("a")])
        #expect(store.progress == nil && !store.hasScanned)
        store.scan()
        #expect(store.progress == ScanProgress.start && store.hasScanned)
        for _ in 0..<2_000 where store.isScanning { await Task.yield() }
        #expect(!store.isScanning)
        #expect(store.progress == nil)
        #expect(store.screenshots.value?.count == 1)
    }
}

@MainActor
struct ScanRaceTests {
    /// A scanner lists the library when it starts. Something deleted after that must not
    /// come back when the scanner finally reports.
    @Test func anItemDeletedWhileScanningDoesNotReappear() async {
        let store = Fixtures.scanStore(screenshots: [Fixtures.screenshot("a"), Fixtures.screenshot("b")])
        store.scan()
        store.removeAssets(["a"]) // deleted before the screenshot list arrives
        for _ in 0..<2_000 where store.isScanning { await Task.yield() }
        #expect(store.screenshots.value?.map(\.id) == ["b"])
        // The next scan starts clean: an id is only held back for the scan it was deleted in.
        store.scan()
        for _ in 0..<2_000 where store.isScanning { await Task.yield() }
        #expect(store.screenshots.value?.map(\.id) == ["a", "b"])
    }

    /// Tapping rescan again and again must end in one finished scan, never a stuck one.
    @Test func restartingAScanMidwayStillFinishesCleanly() async {
        let store = Fixtures.scanStore(screenshots: [Fixtures.screenshot("a")])
        store.scan()
        await Task.yield()
        store.scan()
        store.scan()
        for _ in 0..<2_000 where store.isScanning { await Task.yield() }
        #expect(!store.isScanning)
        #expect(store.progress == nil)
        #expect(store.screenshots.value?.map(\.id) == ["a"])
    }
}
