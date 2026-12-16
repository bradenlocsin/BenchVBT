import XCTest

@MainActor
final class WorkoutFlowTests: XCTestCase {
    private func app(_ args: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + args
        app.launch()
        return app
    }

    private func tap(_ item: XCUIElement) {
        XCTAssertTrue(item.waitForExistence(timeout: 12), item.description)
        item.tap()
    }

    func testFirstLaunchSampleAndOneTimeWelcome() {
        let ui = app("-emptyDemo", "-firstLaunch")
        XCTAssertTrue(ui.staticTexts["Welcome to Repvel"].waitForExistence(timeout: 12))
        tap(ui.buttons["welcome.sample"])
        for _ in 1...5 { tap(ui.buttons["sample.rep"]) }
        XCTAssertTrue(ui.staticTexts["Target reached on rep 5"].waitForExistence(timeout: 5))
        tap(ui.buttons["Done"])
        tap(ui.buttons["welcome.continue"])
        XCTAssertTrue(ui.staticTexts["Connect your watch"].waitForExistence(timeout: 6))
        tap(ui.buttons["welcome.continue"])
        XCTAssertTrue(ui.staticTexts["Try your first set"].waitForExistence(timeout: 6))
        tap(ui.buttons["welcome.continue"])
        XCTAssertTrue(ui.buttons["next.weight"].waitForExistence(timeout: 6))
        XCTAssertFalse(ui.buttons["today.latest"].exists)
        ui.terminate()
        let reopened = app("-emptyDemo", "-repeatLaunch")
        XCTAssertTrue(reopened.buttons["next.weight"].waitForExistence(timeout: 10))
        XCTAssertFalse(reopened.buttons["welcome.continue"].exists)
    }

    func testPrivacyAvailableInSettings() {
        let ui = app("-tab", "settings", "-scrollTo", "about")
        tap(ui.buttons["settings.privacy"])
        XCTAssertTrue(ui.staticTexts["Your training log"].waitForExistence(timeout: 8))
        XCTAssertTrue(ui.navigationBars["Privacy policy"].exists)
    }

    func testUpgradeShowsReleaseOnlyOnce() {
        let ui = app("-upgrade")
        XCTAssertTrue(ui.navigationBars["What's new in 1.7.1"].waitForExistence(timeout: 12))
        tap(ui.buttons["Done"])
        ui.terminate()
        let reopened = app("-repeatLaunch")
        XCTAssertTrue(reopened.navigationBars["Today"].waitForExistence(timeout: 12))
        XCTAssertFalse(reopened.navigationBars["What's new in 1.7.1"].exists)
        XCTAssertFalse(reopened.buttons["welcome.continue"].exists)
    }

    func testManualWeightEntryAndLiftSpecificDefaults() {
        let ui = app("-emptyDemo")
        tap(ui.buttons["next.weight"])
        let field = ui.textFields["weight.input"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        field.typeText("227.5")
        tap(ui.buttons["weight.done"])
        XCTAssertTrue(ui.buttons["next.weight"].label.contains("227.5"))
        tap(ui.buttons["next.lift"])
        tap(ui.buttons["Overhead Press (beta)"])
        XCTAssertTrue(ui.buttons["next.weight"].label.contains("95"))
        tap(ui.buttons["next.lift"])
        tap(ui.buttons["Bench Press"])
        XCTAssertTrue(ui.buttons["next.weight"].label.contains("227.5"))
    }

    func testReportFromSetRequiresNotes() {
        let ui = app("-openSet", "latest", "-scrollBottom")
        tap(ui.buttons["detail.report"])
        let draft = ui.buttons["report.draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertFalse(draft.isEnabled)
        let notes = ui.descendants(matching: .any)["report.notes"].firstMatch
        tap(notes)
        notes.typeText("The lock screen stayed on the previous set.")
        XCTAssertTrue(draft.isEnabled)
        tap(ui.buttons["Close"])
        XCTAssertTrue(ui.buttons["detail.fix"].waitForExistence(timeout: 6))
    }

    func testCorrectMissedRepAndShare() {
        let ui = app("-openSet", "latest")
        tap(ui.buttons["detail.fix"])
        tap(ui.buttons["fix.plus"])
        tap(ui.buttons["fix.save"])
        XCTAssertTrue(ui.staticTexts["6 completed · 5 measured"].waitForExistence(timeout: 8))
        tap(ui.buttons["detail.share"])
        XCTAssertTrue(ui.buttons["share.export"].waitForExistence(timeout: 10))
    }

    func testStoryDragsBothWaysAndStaysShareable() {
        let ui = app("-openSet", "latest", "-shareSet")
        let preview = ui.descendants(matching: .any)["share.preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 12))
        let center = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for x in [0.82, 0.18] {
            let edge = preview.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.48))
            center.press(forDuration: 0.15, thenDragTo: edge, withVelocity: .slow, thenHoldForDuration: 1.5)
            XCTAssertTrue(ui.buttons["share.export"].isHittable)
        }
        tap(ui.buttons["Close"])
        XCTAssertTrue(ui.buttons["detail.share"].waitForExistence(timeout: 6))
    }

    func testConvertSpottedToFailed() {
        let ui = app("-openSet", "latest", "-spottedBench")
        tap(ui.buttons["detail.fix"])
        tap(ui.buttons["fix.detection.0"])
        tap(ui.buttons["Failed"])
        tap(ui.buttons["fix.save"])
        XCTAssertTrue(ui.staticTexts["1 failed"].waitForExistence(timeout: 8))
        XCTAssertFalse(ui.staticTexts["ESTIMATED 1RM"].exists)
        XCTAssertFalse(ui.staticTexts["EPLEY"].exists)
    }

    func testNextSetShortcutAndPractice() {
        let ui = app()
        tap(ui.buttons["today.next"])
        tap(ui.buttons["next.action"])
        XCTAssertTrue(ui.buttons["sample.rep"].waitForExistence(timeout: 8))
        tap(ui.buttons["Done"])
        XCTAssertTrue(ui.buttons["next.weight"].waitForExistence(timeout: 8))
    }

    func testCorrectedOverheadPressKeepsItsSevenMeasurements() {
        let ui = app("-openSet", "latest", "-missedOHP")
        XCTAssertTrue(ui.staticTexts["8 completed · 7 measured"].waitForExistence(timeout: 12))
        let explanation = ui.staticTexts["The added reps have no measured speed or known position. First rep and final loss are unavailable."]
        XCTAssertTrue(explanation.exists)
        XCTAssertFalse(ui.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'target reached'")).firstMatch.exists)
        tap(ui.buttons["detail.fix"])
        tap(ui.buttons["fix.minus"])
        tap(ui.buttons["fix.save"])
        XCTAssertTrue(ui.buttons["detail.fix"].waitForExistence(timeout: 8))
        XCTAssertFalse(ui.staticTexts["8 completed · 7 measured"].exists)
        XCTAssertFalse(explanation.exists)
        tap(ui.buttons["detail.fix"])
        XCTAssertTrue(ui.staticTexts["7 detected by watch"].waitForExistence(timeout: 8))
    }

    func testLiveCardMatchesTrackerAndEndButtonWorks() {
        let ui = app("-demoLive")
        XCTAssertTrue(ui.buttons["live.end"].waitForExistence(timeout: 12))
        XCTAssertFalse(ui.staticTexts["Target reached on rep 5"].exists)
        XCTAssertTrue(ui.staticTexts["Last two reps averaged 19.8% loss, below 20%."].exists)
        tap(ui.buttons["live.end"])
        XCTAssertTrue(ui.navigationBars["Today"].waitForExistence(timeout: 6))
        ui.terminate()
        let hit = app("-demoLive", "-target")
        XCTAssertTrue(hit.staticTexts["Target reached on rep 5"].waitForExistence(timeout: 10))
        hit.terminate()
        let ohp = app("-demoLive", "-target", "-ohp")
        XCTAssertTrue(ohp.buttons["live.end"].waitForExistence(timeout: 10))
        XCTAssertFalse(ohp.staticTexts["Target reached on rep 5"].exists)
        XCTAssertFalse(ohp.staticTexts["Target"].exists)
    }
}
