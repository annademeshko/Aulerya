import XCTest

final class TidyUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        #if !targetEnvironment(simulator)
        throw XCTSkip("UI automation is restricted to simulators. Do not test against a personal library.")
        #endif
    }

    private func requireSyntheticPhotoKitQA() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["TIDY_SYNTHETIC_PHOTOKIT_QA"] == "1",
            "Requires an explicitly designated disposable simulator containing only generated synthetic media."
        )
    }

    @MainActor
    func testAccessibilityDecisionControls() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        capture("quality-accessible-library")
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isHittable)
        first.tap()
        let mark = app.buttons["tidy.sort.mark"]
        let keep = app.buttons["tidy.sort.keep"]
        let review = app.buttons["tidy.sort.review"]
        for control in [mark, keep, review] {
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            XCTAssertFalse(control.label.isEmpty)
        }
        XCTAssertEqual(mark.label, "Mark for deletion")
        XCTAssertEqual(keep.label, "Keep")
        XCTAssertFalse(mark.frame.intersects(keep.frame))
        XCTAssertFalse(mark.frame.intersects(review.frame))
        XCTAssertFalse(keep.frame.intersects(review.frame))
        capture("quality-accessible-sort")
        mark.tap()
        assertProgress(app.staticTexts["tidy.sort.progress"], "1 of 3 sorted")
        review.tap()
        let remove = app.buttons["Remove mark"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        XCTAssertTrue(remove.isHittable)
        capture("quality-accessible-review")
        remove.tap()
        XCTAssertTrue(app.staticTexts["Nothing to delete"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRepeatPassKeepsReviewAndRestartsVideos() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let filter = app.buttons["tidy.library.period"]
        reveal(filter, in: app)
        if filter.frame.maxY > app.frame.height - 110 { app.swipeUp() }
        filter.tap()
        let year = app.buttons["tidy.period.year"]
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        year.tap()
        let options = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{4}"))
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
        options.firstMatch.tap()
        let month = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.period.month.")).firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        month.tap()
        app.buttons["tidy.period.apply"].tap()
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        let mark = app.buttons["tidy.sort.mark"]
        let keep = app.buttons["tidy.sort.keep"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        capture("repeat-photo-uncropped")
        mark.tap()
        assertProgress(progress, "1 of 3 sorted")
        keep.tap()
        assertProgress(progress, "2 of 3 sorted")
        keep.tap()
        assertProgress(progress, "3 of 3 sorted")
        let restart = app.buttons["tidy.sort.restart"]
        XCTAssertTrue(restart.waitForExistence(timeout: 5))
        restart.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        assertProgress(progress, "3 of 3 sorted")
        capture("repeat-completed-month")
        app.buttons["tidy.sort.back"].tap()
        let homeRestart = app.buttons["tidy.library.restart"]
        XCTAssertTrue(homeRestart.waitForExistence(timeout: 5))
        capture("repeat-library")
        homeRestart.tap()
        let start = app.buttons["Start new pass"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        assertProgress(progress, "1 of 3 sorted")
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        app.buttons["tidy.sort.review"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.back"].tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        app.buttons["tidy.sort.back"].tap()
        let videos = app.buttons["tidy.library.videos"]
        for _ in 0..<4 where !videos.isHittable { app.swipeDown() }
        XCTAssertTrue(videos.waitForExistence(timeout: 5))
        videos.tap()
        let videoProgress = app.staticTexts["tidy.video.progress"]
        let videoKeep = app.buttons["tidy.video.keep"]
        XCTAssertTrue(videoKeep.waitForExistence(timeout: 5))
        capture("repeat-video-uncropped")
        for index in 1...3 {
            videoKeep.tap()
            assertProgress(videoProgress, "\(index) of 3 sorted")
        }
        let videoRestart = app.buttons["tidy.video.restart"]
        XCTAssertTrue(videoRestart.waitForExistence(timeout: 5))
        videoRestart.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        assertProgress(videoProgress, "0 of 3 sorted")
        XCTAssertTrue(videoKeep.waitForExistence(timeout: 5))
    }

    @MainActor
    func testCoreAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait])
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        first.tap()
        let mark = app.buttons["tidy.sort.mark"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait])
        mark.tap()
        assertProgress(app.staticTexts["tidy.sort.progress"], "1 of 3 sorted")
        app.buttons["tidy.sort.review"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait])
    }

    @MainActor
    func testLargeTextProfileAndAlbums() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        app.buttons["tidy.library.settings"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
        let deleted = app.staticTexts["Deleted items"]
        let size = app.staticTexts["Deleted media size"]
        reveal(deleted, in: app)
        XCTAssertTrue(deleted.isHittable)
        reveal(size, in: app)
        XCTAssertTrue(size.isHittable)
        capture("quality-accessible-profile")
        app.buttons["tidy.settings.close"].tap()
        let albums = app.buttons["tidy.library.albums"]
        reveal(albums, in: app)
        XCTAssertTrue(albums.isHittable)
        capture("quality-accessible-albums")
        albums.tap()
        XCTAssertTrue(app.buttons["tidy.albums.back"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testHomeReviewAndDirectBack() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        let pending = app.buttons["tidy.library.review"]
        XCTAssertFalse(pending.exists)
        app.buttons["tidy.library.continue"].tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        app.buttons["tidy.sort.mark"].tap()
        assertProgress(progress, "1 of 3 sorted")
        app.buttons["tidy.sort.back"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tidy.leave.confirm"].exists)
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertEqual(pending.label, "Review 1 item")
        XCTAssertTrue(pending.isHittable)
        let resume = app.buttons["tidy.library.continue"]
        XCTAssertTrue(resume.isHittable)
        XCTAssertEqual(resume.frame.midY, pending.frame.midY, accuracy: 3)
        XCTAssertEqual(resume.frame.height, pending.frame.height, accuracy: 3)
        XCTAssertGreaterThanOrEqual(pending.frame.height, 44)
        XCTAssertGreaterThanOrEqual(pending.frame.width, 44)
        XCTAssertFalse(resume.frame.intersects(pending.frame))
        capture("compact-home-actions")
        pending.tap()
        XCTAssertTrue(app.staticTexts["1 photo to delete"].waitForExistence(timeout: 5))
        capture("fast-home-review")
        app.buttons["tidy.review.back"].tap()
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        pending.tap()
        app.buttons["Remove mark"].tap()
        XCTAssertTrue(app.staticTexts["Nothing to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.back"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        XCTAssertFalse(pending.exists)
        XCTAssertTrue(app.buttons["tidy.library.continue"].isHittable)
    }

    @MainActor
    func testFixtureLaunchPerformance() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            app.launch()
            XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
            app.terminate()
        }
    }

    @MainActor
    func testFixtureDecisionPerformance() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        first.tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric(application: app)], options: options) {
            app.buttons["tidy.sort.keep"].tap()
            assertProgress(progress, "1 of 3 sorted")
            app.buttons["tidy.sort.undo"].tap()
            assertProgress(progress, "0 of 3 sorted")
        }
    }

    @MainActor
    func testAlbumCardsHaveEqualHeight() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let empty = app.buttons["tidy.library.album.empty"]
        let favorites = app.buttons["tidy.library.album.fixture-favorites"]
        reveal(empty, in: app)
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        XCTAssertTrue(favorites.waitForExistence(timeout: 5))
        XCTAssertTrue(empty.isHittable && favorites.isHittable)
        XCTAssertGreaterThanOrEqual(empty.frame.height, 170)
        XCTAssertEqual(empty.frame.height, favorites.frame.height, accuracy: 1)
        XCTAssertEqual(empty.frame.minY, favorites.frame.minY, accuracy: 1)
        XCTAssertEqual(empty.frame.width, favorites.frame.width, accuracy: 1)
        capture("equal-height-album-cards")
        empty.tap()
        XCTAssertTrue(app.buttons["tidy.albums.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Empty albums"].exists || app.staticTexts["Empty albums"].exists)
    }

    @MainActor
    func testFoldersAlbumsAndProfile() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        capture("folder-library")
        let large = app.buttons["tidy.library.large"]
        XCTAssertTrue(large.waitForExistence(timeout: 5))
        large.tap()
        let sort = app.buttons["tidy.collection.photos"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        let videos = app.buttons["tidy.collection.videos"]
        XCTAssertTrue(videos.waitForExistence(timeout: 5))
        XCTAssertTrue(sort.isHittable && videos.isHittable)
        XCTAssertEqual(sort.frame.midY, videos.frame.midY, accuracy: 3)
        XCTAssertEqual(sort.frame.height, videos.frame.height, accuracy: 3)
        XCTAssertEqual(sort.frame.width, videos.frame.width, accuracy: 3)
        XCTAssertGreaterThanOrEqual(sort.frame.height, 44)
        XCTAssertFalse(sort.frame.intersects(videos.frame))
        capture("large-collection-media-actions")
        videos.tap()
        XCTAssertTrue(app.staticTexts["tidy.video.progress"].waitForExistence(timeout: 5))
        app.buttons["tidy.video.back"].tap()
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        sort.tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let initial = progress.label
        app.buttons["tidy.sort.mark"].tap()
        let predicate = NSPredicate(format: "label != %@", initial)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: progress)], timeout: 5), .completed)
        app.buttons["tidy.sort.review"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.back"].tap()
        app.buttons["tidy.sort.undo"].tap()
        assertProgress(progress, initial)
        app.buttons["tidy.sort.back"].tap()
        app.buttons["tidy.collection.back"].tap()
        XCTAssertTrue(large.waitForExistence(timeout: 5))
        app.buttons["tidy.library.settings"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Deleted items"].exists)
        XCTAssertTrue(app.staticTexts["Media & free space"].exists)
        XCTAssertTrue(app.staticTexts["tidy.profile.storage.available"].label.contains("200"))
        XCTAssertTrue(app.staticTexts["tidy.profile.media.photos"].label.contains("195"))
        XCTAssertTrue(app.staticTexts["tidy.profile.media.videos"].label.contains("105"))
        capture("profile-summary")
        app.buttons["tidy.settings.close"].tap()
        let albums = app.buttons["tidy.library.albums"]
        reveal(albums, in: app)
        albums.tap()
        XCTAssertTrue(app.buttons["tidy.albums.back"].waitForExistence(timeout: 5))
        capture("albums-list")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Favorites")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["tidy.sort.progress"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tidy.collection.photos"].exists)
        app.buttons["tidy.sort.back"].tap()
        XCTAssertTrue(app.buttons["tidy.albums.back"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
    }

    @MainActor
    func testPeriodFilterAndSwipeAlignment() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let filter = app.buttons["tidy.library.period"]
        reveal(filter, in: app)
        if filter.frame.maxY > app.frame.height - 110 { app.swipeUp() }
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        let monthQuery = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month."))
        let originalCount = monthQuery.count
        XCTAssertGreaterThan(originalCount, 1)
        let first = monthQuery.firstMatch
        capture("refined-library")
        filter.tap()
        let year = app.buttons["tidy.period.year"]
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        year.tap()
        let options = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{4}"))
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
        options.firstMatch.tap()
        let month = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.period.month.")).firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        month.tap()
        capture("period-picker")
        app.buttons["tidy.period.apply"].tap()
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        XCTAssertEqual(monthQuery.count, 1)
        monthQuery.firstMatch.tap()
        let mark = app.buttons["tidy.sort.mark"]
        let review = app.buttons["tidy.sort.review"]
        let keep = app.buttons["tidy.sort.keep"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        XCTAssertEqual(review.frame.midY, mark.frame.midY, accuracy: 3)
        XCTAssertEqual(keep.frame.midY, mark.frame.midY, accuracy: 3)
        XCTAssertEqual(review.frame.midX, (mark.frame.midX + keep.frame.midX) / 2, accuracy: 3)
        capture("refined-sort")
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        let root = app.coordinate(withNormalizedOffset: .zero)
        let center = root.withOffset(CGVector(dx: app.frame.width * 0.5, dy: app.frame.height * 0.45))
        center.press(forDuration: 0.15, thenDragTo: center.withOffset(CGVector(dx: 20, dy: 0)))
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        center.press(forDuration: 0.1, thenDragTo: root.withOffset(CGVector(dx: app.frame.width * 0.9, dy: app.frame.height * 0.45)))
        let advanced = NSPredicate(format: "label == %@", "1 of 3 sorted")
        expectation(for: advanced, evaluatedWith: progress)
        waitForExpectations(timeout: 5)
        app.buttons["tidy.sort.back"].tap()
        XCTAssertFalse(app.buttons["tidy.leave.confirm"].exists)
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        XCTAssertEqual(monthQuery.count, 1)
        filter.tap()
        app.buttons["tidy.period.reset"].tap()
        app.buttons["tidy.period.apply"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(monthQuery.count, originalCount)
    }

    @MainActor
    func testFixtureLibraryAndSortingFlow() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        capture("tidy-library")
        first.tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        capture("tidy-sort")
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        let mark = app.buttons["tidy.sort.mark"]
        XCTAssertTrue(mark.exists)
        mark.tap()
        assertProgress(progress, "1 of 3 sorted")
        app.buttons["tidy.sort.undo"].tap()
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        mark.tap()
        assertProgress(progress, "1 of 3 sorted")
        app.buttons["tidy.sort.review"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        capture("tidy-review")
        app.buttons["Remove mark"].tap()
        XCTAssertTrue(app.staticTexts["Nothing to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.back"].tap()
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        app.buttons["tidy.sort.keep"].tap()
        assertProgress(progress, "1 of 3 sorted")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.47))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.47))
        start.press(forDuration: 0.05, thenDragTo: end)
        assertProgress(progress, "2 of 3 sorted")
        app.buttons["tidy.sort.undo"].tap()
        assertProgress(progress, "1 of 3 sorted")
        app.buttons["tidy.sort.back"].tap()
        XCTAssertFalse(app.buttons["tidy.leave.confirm"].exists)
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        assertProgress(progress, "1 of 3 sorted")
    }

    @MainActor
    func testTutorialReplayAndMonthAchievement() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let settings = app.buttons["tidy.library.settings"]
        XCTAssertEqual(settings.frame.width, 44, accuracy: 1)
        XCTAssertEqual(settings.frame.height, 44, accuracy: 1)
        settings.tap()
        let tutorial = app.buttons["tidy.settings.tutorial"]
        reveal(tutorial, in: app)
        XCTAssertTrue(tutorial.waitForExistence(timeout: 5))
        XCTAssertEqual(tutorial.label, "Replay intro & onboarding")
        tutorial.tap()
        XCTAssertTrue(app.staticTexts["tidy.permission.title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tidy.permission.title"].label, "aulerya.")
        XCTAssertTrue(app.descendants(matching: .any)["tidy.permission.demo"].firstMatch.exists)
        capture("permission-tutorial")
        let explanation = app.descendants(matching: .any)["tidy.tutorial.review"].firstMatch
        reveal(explanation, in: app)
        XCTAssertTrue(explanation.exists)
        XCTAssertTrue(explanation.label.contains("unmark items in Review"))
        capture("permission-tutorial-safety")
        let demo = app.descendants(matching: .any)["tidy.permission.demo"].firstMatch
        let finished = NSPredicate(format: "value CONTAINS %@", "Three sample photos sorted")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finished, object: demo)], timeout: 12), .completed)
        capture("tutorial-final-achievement")
        app.buttons["tidy.permission.continue"].tap()
        XCTAssertTrue(app.staticTexts["tidy.privacy.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tidy.permission.continue"].exists)
        for id in ["local", "account", "control"] {
            let promise = app.descendants(matching: .any)["tidy.privacy." + id].firstMatch
            reveal(promise, in: app)
            XCTAssertTrue(promise.exists)
        }
        capture("privacy-introduction")
        app.buttons["tidy.privacy.back"].tap()
        XCTAssertTrue(app.staticTexts["tidy.permission.title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tidy.permission.title"].label, "aulerya.")
        app.buttons["tidy.permission.continue"].tap()
        XCTAssertTrue(app.staticTexts["tidy.privacy.title"].waitForExistence(timeout: 5))
        app.buttons["tidy.permission.allow"].tap()
        XCTAssertTrue(app.buttons["tidy.settings.close"].waitForExistence(timeout: 5))
        app.buttons["tidy.settings.close"].tap()
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        let keep = app.buttons["tidy.sort.keep"]
        for index in 0..<3 {
            XCTAssertTrue(keep.waitForExistence(timeout: 5))
            keep.tap()
            assertProgress(app.staticTexts["tidy.sort.progress"], "\(index + 1) of 3 sorted")
        }
        XCTAssertFalse(app.staticTexts["MONTH COMPLETE"].exists)
        XCTAssertTrue(app.staticTexts["Everything stays"].waitForExistence(timeout: 5))
        capture("achievement-month-complete")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Back to Library")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testBackFromSwipeScreenByPhysicalTap() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        for iteration in 0..<3 {
            if iteration == 1 {
                app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Continue sorting")).firstMatch.tap()
            } else {
                first.tap()
            }
            let back = app.buttons["tidy.sort.back"]
            XCTAssertTrue(back.waitForExistence(timeout: 5))
            XCTAssertTrue(back.isHittable)
            XCTAssertEqual(back.frame.width, 44, accuracy: 1)
            XCTAssertEqual(back.frame.height, 44, accuracy: 1)
            if iteration == 2 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.43))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.43)))
                assertProgress(app.staticTexts["tidy.sort.progress"], "1 of 3 sorted")
            }
            // Coordinate tap exercises hit testing, not only the accessibility action.
            let frame = back.frame
            let root = app.coordinate(withNormalizedOffset: .zero)
            root.withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: frame.midY - app.frame.minY)).tap()
            XCTAssertFalse(app.buttons["tidy.leave.confirm"].exists)
            XCTAssertTrue(library.waitForExistence(timeout: 5))
            XCTAssertFalse(back.exists)
        }
    }

    @MainActor
    func testMediaNavigationAndReview() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        capture("media-library")
        app.buttons["tidy.library.similar"].tap()
        let group = app.buttons["tidy.duplicates.group"].firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 8))
        capture("media-duplicates")
        group.tap()
        XCTAssertTrue(app.buttons["tidy.compare.back"].waitForExistence(timeout: 5))
        capture("media-compare")
        app.buttons.matching(identifier: "tidy.compare.photo").element(boundBy: 1).tap()
        app.buttons["tidy.compare.apply"].tap()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.tap()
        app.buttons["tidy.compare.back"].tap()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        app.buttons["tidy.duplicates.review"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.back"].tap()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tidy.library.duplicates"].exists)
        let possible = app.buttons.matching(identifier: "tidy.duplicates.group").element(boundBy: 1)
        XCTAssertTrue(possible.waitForExistence(timeout: 5))
        reveal(possible, in: app)
        possible.tap()
        XCTAssertTrue(app.buttons["tidy.compare.photo"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["tidy.compare.photo"].firstMatch.tap()
        capture("similar-compare-selected")
        app.buttons["tidy.compare.apply"].tap()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        app.buttons["tidy.duplicates.review"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Remove mark")).count, 2)
        capture("similar-combined-review")
        app.buttons["tidy.review.back"].tap()
        XCTAssertTrue(app.buttons["tidy.duplicates.back"].waitForExistence(timeout: 5))
        app.buttons["tidy.duplicates.back"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        app.buttons["tidy.library.videos"].tap()
        let play = app.buttons["tidy.video.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Pause")
        let sound = app.buttons["tidy.video.sound"]
        XCTAssertEqual(sound.label, "Unmute")
        capture("media-video")
        sound.tap()
        XCTAssertEqual(sound.label, "Mute")
        sound.tap()
        XCTAssertEqual(sound.label, "Unmute")
        play.tap()
        XCTAssertEqual(play.label, "Play")
        app.buttons["tidy.video.mark"].tap()
        assertProgress(app.staticTexts["tidy.video.progress"], "1 of 3 sorted")
        app.buttons["tidy.video.review"].tap()
        XCTAssertTrue(app.staticTexts["1 video to delete"].waitForExistence(timeout: 5))
        capture("media-review")
        app.buttons["tidy.review.back"].tap()
        app.buttons["tidy.video.back"].tap()
        XCTAssertFalse(app.buttons["tidy.leave.confirm"].exists)
        XCTAssertTrue(library.waitForExistence(timeout: 5))
    }

    @MainActor
    func testScanStopAndBack() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture", "--tidy-scan-hold-qa"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        app.buttons["tidy.library.similar"].tap()
        let stop = app.buttons["tidy.similar.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Back to library"].exists)
        capture("scan-compact")
        app.buttons["tidy.duplicates.back"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        app.buttons["tidy.library.similar"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        XCTAssertTrue(app.staticTexts["Scan stopped"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Start scan"].exists)
        capture("scan-stopped")
        app.buttons["Start scan"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        app.buttons["tidy.duplicates.back"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
    }

    @MainActor
    func testRealVideoStableDeckSyntheticOnly() throws {
        try requireSyntheticPhotoKitQA()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-deletion-qa"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 15))
        app.buttons["tidy.library.videos"].tap()
        let date = app.staticTexts["tidy.video.date"]
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        let initialDate = date.frame
        let progress = app.staticTexts["tidy.video.progress"]
        let initialProgress = progress.frame
        let play = app.buttons["tidy.video.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 20))
        XCTAssertEqual(play.label, "Pause")
        XCTAssertEqual(date.frame.midY, initialDate.midY, accuracy: 1)
        XCTAssertEqual(progress.frame.midY, initialProgress.midY, accuracy: 1)
        capture("real-stable-video")
        XCTAssertEqual(app.buttons["tidy.video.sound"].label, "Unmute")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertEqual(play.label, "Pause")
        play.tap()
        XCTAssertEqual(play.label, "Play")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertEqual(play.label, "Play")
        play.tap()
        XCTAssertEqual(play.label, "Pause")
    }

    @MainActor
    func testNativeSettingsAndVideoSwipe() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-fixture"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        app.buttons["tidy.library.settings"].tap()
        XCTAssertTrue(app.buttons["tidy.settings.close"].waitForExistence(timeout: 5))
        capture("native-settings")
        XCTAssertFalse(app.buttons["tidy.settings.appearance"].exists)
        app.buttons["tidy.settings.close"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        app.buttons["tidy.library.videos"].tap()
        let playback = app.buttons["tidy.video.play"]
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        XCTAssertEqual(playback.label, "Pause")
        XCTAssertEqual(app.buttons["tidy.video.sound"].label, "Unmute")
        let progress = app.staticTexts["tidy.video.progress"]
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        capture("stable-video")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.43))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.43)))
        assertProgress(progress, "1 of 3 sorted")
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        XCTAssertEqual(playback.label, "Pause")
        XCTAssertEqual(app.buttons["tidy.video.sound"].label, "Unmute")
        app.buttons["tidy.video.undo"].tap()
        XCTAssertEqual(progress.label, "0 of 3 sorted")
        app.buttons["tidy.video.back"].tap()
        XCTAssertFalse(app.buttons["tidy.leave.confirm"].exists)
        XCTAssertTrue(library.waitForExistence(timeout: 5))
    }

    @MainActor
    private func assertProgress(_ element: XCUIElement, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label == %@", value)
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: 5)
        XCTAssertEqual(result, .completed, file: file, line: line)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testActualLibraryAfterSimulatorPermissionGrant() throws {
        try requireSyntheticPhotoKitQA()
        // This test must run on the designated simulator with synthetic media and full access.
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 10))
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 10))
    }
    #if targetEnvironment(simulator)
    @MainActor
    func testRealDeletionSyntheticOnly() throws {
        try requireSyntheticPhotoKitQA()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-deletion-qa"]
        app.launch()
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        first.tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "0 of 2 sorted")
        app.buttons["tidy.sort.mark"].tap()
        assertProgress(progress, "1 of 2 sorted")
        app.buttons["tidy.sort.review"].tap()
        XCTAssertTrue(app.buttons["tidy.review.delete"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tidy.review.delete"].isEnabled)
        app.buttons["tidy.review.delete"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cancelPredicate = NSPredicate(format: "label IN %@", ["Cancel", "Don't Allow", "Don’t Allow", "Отмена", "Не разрешать", "Не удалять", "Nicht erlauben", "Abbrechen"])
        let cancel = springboard.alerts.buttons.matching(cancelPredicate).firstMatch
        let appCancel = app.alerts.buttons.matching(cancelPredicate).firstMatch
        if cancel.waitForExistence(timeout: 6) { cancel.tap() }
        else { XCTAssertTrue(appCancel.waitForExistence(timeout: 5)); appCancel.tap() }
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 8))
        app.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["Remove mark"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tidy.review.delete"].isEnabled)
        app.buttons["tidy.review.delete"].tap()
        let deletePredicate = NSPredicate(format: "label BEGINSWITH[c] %@ OR label BEGINSWITH[c] %@ OR label BEGINSWITH[c] %@", "Delete", "Удалить", "Löschen")
        let confirm = springboard.alerts.buttons.matching(deletePredicate).firstMatch
        let appConfirm = app.alerts.buttons.matching(deletePredicate).firstMatch
        if confirm.waitForExistence(timeout: 6) { confirm.tap() }
        else { XCTAssertTrue(appConfirm.waitForExistence(timeout: 5)); appConfirm.tap() }
        XCTAssertTrue(app.staticTexts["Nice work!"].waitForExistence(timeout: 10))
        let summary = app.staticTexts["tidy.achievement.result.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "1 photo deleted")
        XCTAssertFalse(app.staticTexts["PHOTO DELETED"].exists)
        XCTAssertFalse(app.staticTexts["Photos deleted"].exists)
        capture("achievement-month-result")
        app.buttons["tidy.result.done"].tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "0 of 1 sorted")
        app.buttons["tidy.sort.keep"].tap()
        assertProgress(progress, "1 of 1 sorted")
        app.terminate()
        app.launch()
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "1 of 1 sorted")
    }
    @MainActor
    func testRealLargeSizeSyntheticOnly() throws {
        try requireSyntheticPhotoKitQA()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-deletion-qa", "--tidy-size-stream-qa"]
        app.launch()
        XCTAssertTrue(app.staticTexts["tidy.library.title"].waitForExistence(timeout: 20))
        let large = app.buttons["tidy.library.large"]
        XCTAssertTrue(large.waitForExistence(timeout: 10))
        large.tap()
        XCTAssertTrue(app.buttons["tidy.collection.photos"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.staticTexts["1 item"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "MB")).firstMatch.exists)
        capture("real-large-measured")
        app.buttons["tidy.collection.back"].tap()
        XCTAssertTrue(large.waitForExistence(timeout: 5))
        capture("real-library-measured")
    }

    @MainActor
    func testUnifiedSimilarDeletionSyntheticOnly() throws {
        try requireSyntheticPhotoKitQA()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-deletion-qa"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 15))
        app.buttons["tidy.library.similar"].tap()
        XCTAssertTrue(app.staticTexts["2 identical photos"].waitForExistence(timeout: 30))
        capture("unified-real-matches")
        app.buttons["tidy.duplicates.review"].tap()
        XCTAssertTrue(app.staticTexts["1 photo to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.delete"].tap()
        systemDeletionButton(app: app, confirm: false)
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 10))
        app.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["1 photo to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.delete"].tap()
        systemDeletionButton(app: app, confirm: true)
        XCTAssertTrue(app.staticTexts["Nice work!"].waitForExistence(timeout: 12))
        let summary = app.staticTexts["tidy.achievement.result.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "1 photo deleted")
        XCTAssertFalse(app.staticTexts["PHOTO DELETED"].exists)
        XCTAssertFalse(app.staticTexts["Photos deleted"].exists)
        capture("unified-real-result")
        app.buttons["tidy.result.done"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        app.buttons["tidy.library.similar"].tap()
        if app.buttons["Try again"].waitForExistence(timeout: 3) { app.buttons["Try again"].tap() }
        XCTAssertTrue(app.staticTexts["No matches found"].waitForExistence(timeout: 20))
        capture("unified-real-clear")
    }

    @MainActor
    func testRealMediaDeletionSyntheticOnly() throws {
        try requireSyntheticPhotoKitQA()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tidy-deletion-qa"]
        app.launch()
        let library = app.staticTexts["tidy.library.title"]
        XCTAssertTrue(library.waitForExistence(timeout: 15))
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tidy.month.")).firstMatch
        reveal(first, in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        app.swipeDown()
        reveal(app.buttons["tidy.library.similar"], in: app)
        app.buttons["tidy.library.similar"].tap()
        let group = app.buttons["tidy.duplicates.group"].firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["2 identical photos"].exists)
        capture("real-duplicates")
        app.buttons["tidy.duplicates.review"].tap()
        XCTAssertTrue(app.staticTexts["1 photo to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.delete"].tap()
        systemDeletionButton(app: app, confirm: false)
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 10))
        app.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["1 photo to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.delete"].tap()
        systemDeletionButton(app: app, confirm: true)
        XCTAssertTrue(app.staticTexts["Nice work!"].waitForExistence(timeout: 12))
        let summary = app.staticTexts["tidy.achievement.result.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "1 photo deleted")
        XCTAssertFalse(app.staticTexts["PHOTO DELETED"].exists)
        XCTAssertFalse(app.staticTexts["Photos deleted"].exists)
        app.buttons["tidy.result.done"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        first.tap()
        let progress = app.staticTexts["tidy.sort.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "0 of 2 sorted")
        app.buttons["tidy.sort.mark"].tap()
        assertProgress(progress, "1 of 2 sorted")
        app.buttons["tidy.sort.back"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        app.buttons["tidy.library.videos"].tap()
        let pause = app.buttons["tidy.video.play"]
        XCTAssertTrue(pause.waitForExistence(timeout: 15))
        XCTAssertEqual(pause.label, "Pause")
        XCTAssertEqual(app.buttons["tidy.video.sound"].label, "Unmute")
        capture("real-video-autoplay")
        let slider = app.descendants(matching: .any)["Playback position"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        let predicate = NSPredicate { _, _ in
            (slider.value as? String).map { !$0.hasPrefix("0 seconds") } ?? false
        }
        expectation(for: predicate, evaluatedWith: slider)
        waitForExpectations(timeout: 5)
        capture("real-video-playing")
        pause.tap()
        app.buttons["tidy.video.mark"].tap()
        assertProgress(app.staticTexts["tidy.video.progress"], "1 of 1 sorted")
        app.buttons["tidy.video.review"].tap()
        XCTAssertTrue(app.staticTexts["2 items to delete"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["1 photo · 1 video"].exists)
        capture("real-mixed-review")
        app.buttons["tidy.review.delete"].tap()
        systemDeletionButton(app: app, confirm: false)
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 10))
        app.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["2 items to delete"].waitForExistence(timeout: 5))
        app.buttons["tidy.review.delete"].tap()
        systemDeletionButton(app: app, confirm: true)
        let mixedSummary = app.staticTexts["tidy.achievement.result.summary"]
        XCTAssertTrue(mixedSummary.waitForExistence(timeout: 12))
        XCTAssertEqual(mixedSummary.label, "1 photo and 1 video deleted")
        XCTAssertFalse(app.staticTexts["ITEMS DELETED"].exists)
        app.buttons["tidy.result.done"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        app.buttons["tidy.library.videos"].tap()
        XCTAssertTrue(app.staticTexts["No videos to sort"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func systemDeletionButton(app: XCUIApplication, confirm: Bool) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let predicate = confirm
            ? NSPredicate(format: "label BEGINSWITH[c] %@ OR label BEGINSWITH[c] %@ OR label BEGINSWITH[c] %@", "Delete", "Удалить", "Löschen")
            : NSPredicate(format: "label IN %@", ["Cancel", "Don't Allow", "Don’t Allow", "Отмена", "Не разрешать", "Не удалять", "Nicht erlauben", "Abbrechen"])
        let button = springboard.alerts.buttons.matching(predicate).firstMatch
        if button.waitForExistence(timeout: 6) { button.tap() }
        else {
            let local = app.alerts.buttons.matching(predicate).firstMatch
            XCTAssertTrue(local.waitForExistence(timeout: 5))
            local.tap()
        }
    }
    #endif

}
