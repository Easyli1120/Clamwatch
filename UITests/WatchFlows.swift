import XCTest

final class WatchFlows: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            let targetAbove = element.exists && element.frame.maxY < app.frame.midY
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.40))
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.73))
            (targetAbove ? top : bottom).press(forDuration: 0.12, thenDragTo: targetAbove ? bottom : top,
                                               withVelocity: .slow, thenHoldForDuration: 0.12)
        }
        XCTAssertTrue(element.isHittable, element.debugDescription)
    }

    private func swipePage(_ app: XCUIApplication, left: Bool = true) {
        let near = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.55))
        let far = app.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.55))
        (left ? near : far).press(forDuration: 0.06, thenDragTo: left ? far : near,
                                  withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func showPage(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(app.buttons["settings"].firstMatch.waitForExistence(timeout: 8))
        for _ in 0..<4 {
            if button.exists && button.isHittable { break }
            swipePage(app)
            if button.waitForExistence(timeout: 2) && button.isHittable { break }
        }
        XCTAssertTrue(button.isHittable, app.debugDescription)
        return button
    }

    func testDashboardSwipesThroughPages() {
        let app = XCUIApplication()
        app.launch()
        // Both the permission prompt and the data card belong to the first page.
        let firstPage = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["reading", "requestHRVAccess"])).firstMatch
        XCTAssertTrue(firstPage.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["showPulse"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["history"].exists)
        XCTAssertFalse(app.buttons["workouts"].exists)
        for id in ["journal", "recovery"] {
            swipePage(app)
            let page = app.buttons[id].firstMatch
            XCTAssertTrue(page.waitForExistence(timeout: 5) && page.isHittable, app.debugDescription)
            XCTAssertTrue(app.buttons["settings"].exists)
            XCTAssertFalse(app.buttons["history"].exists)
        }
        swipePage(app, left: false)
        XCTAssertTrue(app.buttons["journal"].firstMatch.waitForExistence(timeout: 5))
    }

    private func openSleep(fixture: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let fixture {
            app.launchEnvironment["ZHIXI_TEST_SLEEP"] = fixture
            app.launchArguments += ["-AppleLocale", "zh_CN"]
        }
        app.launch()
        let recovery = showPage("recovery", in: app)
        let score = app.descendants(matching: .any)["sleepScoreValue"].firstMatch
        for _ in 0..<2 {
            guard app.buttons["settings"].exists, recovery.isHittable else { break }
            recovery.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.50)).tap()
            if score.waitForExistence(timeout: 3) { return app }
        }
        XCTAssertTrue(score.waitForExistence(timeout: 5), app.debugDescription)
        return app
    }

    func testSleepOpensFromDashboard() {
        let app = openSleep()
        let score = app.descendants(matching: .any)["sleepScoreValue"].firstMatch
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertEqual(score.label, "知息睡眠评分")
        for (id, label) in [("awake", "清醒"), ("rem", "快速眼动"), ("deep", "深度睡眠"), ("core", "核心睡眠")] {
            let row = app.descendants(matching: .any)["sleepStage-\(id)"].firstMatch
            scrollTo(row, in: app)
            XCTAssertEqual(row.label, label)
            XCTAssertNotNil(row.value)
        }
    }

    #if targetEnvironment(simulator)
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testSettingsHaveSamePositionAndOpenOnEveryPage() {
        let app = XCUIApplication()
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        app.launchEnvironment["ZHIXI_TEST_PULSE"] = "available"
        app.launchEnvironment["ZHIXI_TEST_SLEEP"] = "complete"
        app.launchArguments = ["-signalKind", "hrv", "-AppleLocale", "zh_CN", "-dialPalette", "深薄荷"]
        app.launch()
        let gear = app.buttons["settings"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 8))
        let initial = gear.frame
        for (id, shot) in [("reading", "PressureHome"), ("journal", "Water"), ("recovery", "Sleep")] {
            let page = showPage(id, in: app)
            XCTAssertTrue(gear.isHittable)
            XCTAssertEqual(gear.frame, initial)
            XCTAssertEqual(gear.label, "设置")
            capture(shot)
            gear.tap()
            XCTAssertTrue(app.buttons["drinkReminders"].waitForExistence(timeout: 5))
            app.navigationBars.firstMatch.buttons.firstMatch.tap()
            XCTAssertTrue(page.waitForExistence(timeout: 5) && page.isHittable)
        }
    }

    func testStressUsesStationaryHeartRateAndExplainsRank() {
        let app = XCUIApplication()
        app.launchArguments = ["-pulseAccessRequested", "YES"]
        app.launchEnvironment["ZHIXI_TEST_PULSE"] = "available"
        app.launchEnvironment["ZHIXI_TEST_SLEEP"] = "complete"
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        app.launch()
        XCTAssertTrue(app.buttons["reading"].firstMatch.waitForExistence(timeout: 8))
        let summary = app.descendants(matching: .any)["pulseSummary"].firstMatch
        let shortcut = app.buttons["showPulse"].firstMatch
        XCTAssertTrue(shortcut.waitForExistence(timeout: 5))
        let status = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS '平稳'"), object: shortcut)
        XCTAssertEqual(XCTWaiter.wait(for: [status], timeout: 7), .completed, shortcut.debugDescription)
        XCTAssertTrue((shortcut.value as? String)?.contains("59") == true)
        capture("PressureHome")
        shortcut.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5), app.debugDescription)
        let summaryText = summary.label + (summary.value as? String ?? "")
        XCTAssertTrue(summaryText.contains("72") && summaryText.contains("比平时高"), summary.debugDescription)
        let limitation = app.staticTexts["pulseLimitation"].firstMatch
        XCTAssertTrue(limitation.waitForExistence(timeout: 5))
        XCTAssertTrue(limitation.label.contains("不能单独判断心理压力"))
        capture("Pulse")
        let explanation = app.staticTexts["pulseExplanation"].firstMatch
        scrollTo(explanation, in: app)
        XCTAssertTrue(explanation.label.contains("静止心率接近平时"))
        let hrv = app.staticTexts["pulseHRV"].firstMatch
        scrollTo(hrv, in: app)
        XCTAssertTrue(hrv.label.contains("54.2 ms"), hrv.debugDescription)
        let sleep = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '睡眠  ·'")).firstMatch
        scrollTo(sleep, in: app)
        XCTAssertTrue(sleep.isHittable)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '近期活动' OR label BEGINSWITH '活动  ·'")).firstMatch.exists)
        capture("PulseDetails")
    }

    func testPressureWithoutHRVAndPreviousReference() {
        let app = XCUIApplication()
        app.launchArguments = ["-pulseAccessRequested", "YES", "-signalKind", "hrv", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "empty"
        for (fixture, label, value, state) in [
            ("available", "压力参考", "59", "平稳"),
            ("previous", "上次参考", "59", "待更新"),
            ("learning", "静止心率", "72", "3/7")
        ] {
            app.launchEnvironment["ZHIXI_TEST_PULSE"] = fixture
            app.launch()
            let home = app.buttons["showPulse"].firstMatch
            XCTAssertTrue(home.waitForExistence(timeout: 8))
            let match = NSPredicate(format: "label == %@ AND value CONTAINS %@ AND value CONTAINS %@", label, value, state)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: home)],
                                         timeout: 8), .completed, home.debugDescription)
            XCTAssertTrue(home.isHittable)
            XCTAssertTrue(app.buttons["reading"].firstMatch.isHittable)
            capture("Pressure-" + fixture)
            app.terminate()
        }
    }

    func testPressureRechecksWhileDashboardStaysOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-pulseAccessRequested", "YES"]
        app.launchEnvironment["ZHIXI_TEST_PULSE"] = "scheduled"
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        app.launch()
        let shortcut = app.buttons["showPulse"].firstMatch
        XCTAssertTrue(shortcut.waitForExistence(timeout: 8))
        // The simulator fixture compresses each minute into one second.
        for title in ["平稳", "心率上浮"] {
            let change = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", title), object: shortcut)
            XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 10), .completed, shortcut.debugDescription)
        }
        capture("PressureChanged")
    }

    func testSimpleHomeOpensMeasurementDetails() {
        let app = XCUIApplication()
        app.launchArguments = ["-pulseAccessRequested", "YES", "-signalKind", "hrv"]
        app.launchEnvironment["ZHIXI_TEST_PULSE"] = "available"
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        app.launch()
        let reading = app.buttons["reading"].firstMatch
        XCTAssertTrue(reading.waitForExistence(timeout: 8))
        XCTAssertTrue((reading.value as? String)?.contains("54.2") == true)
        let status = app.buttons["showPulse"].firstMatch
        XCTAssertTrue(status.isHittable)
        XCTAssertLessThanOrEqual(status.frame.maxY, app.frame.maxY - 9)
        reading.tap()
        let value = app.staticTexts["readingDetailValue"].firstMatch
        XCTAssertTrue(value.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(value.label.contains("54.2"))
        XCTAssertTrue(app.staticTexts["readingDetailTime"].firstMatch.label.contains("测量于"))
        capture("HRVDetail")
        let interval = app.staticTexts["hrvSamplingInterval"].firstMatch
        scrollTo(interval, in: app)
        XCTAssertTrue(interval.label.contains("分钟"))
        capture("HRVInterval")
    }

    func testWatchSleepAuthorizationWithoutPhone() {
        // No preview or paired app. Exercise the real local HealthKit query on a simulator.
        let app = openSleep()
        let access = app.buttons["allowWatchSleep"].firstMatch
        let refresh = app.buttons["refreshPhoneSleep"].firstMatch
        if access.exists {
            scrollTo(access, in: app)
            capture("SleepAccess")
            access.tap()
            acceptWatchPermissions(untilEnabled: refresh)
        }
        XCTAssertTrue(refresh.waitForExistence(timeout: 6), app.debugDescription)
        scrollTo(refresh, in: app)
        XCTAssertTrue(refresh.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        refresh.tap()
        XCTAssertTrue(refresh.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        XCTAssertFalse(app.staticTexts["请将 iPhone 放在附近，打开手机上的「知息」同步睡眠。"].exists)
        capture("SleepStandalone")
    }

    func testSleepPagesSwitchInBothDirections() {
        let app = openSleep(fixture: "history")
        let duration = app.descendants(matching: .any)["sleepDuration"].firstMatch
        XCTAssertEqual(duration.value as? String, "7小时50分")
        let picker = app.buttons["sleepDatePicker"].firstMatch
        let original = picker.label
        let score = app.descendants(matching: .any)["sleepScoreValue"].firstMatch
        XCTAssertEqual(score.value as? String, "92 分")
        capture("SleepDetail")
        let source = app.staticTexts["sleepSource"].firstMatch
        XCTAssertTrue(source.label.contains("手表读取"), source.label)
        swipePage(app)
        XCTAssertEqual(duration.value as? String, "6小时", app.debugDescription)
        XCTAssertTrue(source.label.contains("iPhone 同步"), source.label)
        XCTAssertNotEqual(picker.label, original)
        XCTAssertNotEqual(score.value as? String, "92 分")
        XCTAssertTrue((score.value as? String)?.hasSuffix(" 分") == true)
        capture("SleepPrevious")
        swipePage(app, left: false)
        XCTAssertEqual(duration.value as? String, "7小时50分")
        XCTAssertEqual(picker.label, original)
        XCTAssertEqual(score.value as? String, "92 分")
    }

    func testAfterDrinkSchedulesOneReminder() {
        let app = XCUIApplication()
        app.launch()
        openAlertSettings(in: app)
        let reminders = app.buttons["drinkReminders"]
        reminders.tap()
        let toggle = app.descendants(matching: .any)["hydrationEnabled"].firstMatch
        XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        if toggle.value as? String != "1" { toggle.tap() }
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        _ = allowCalmWatchNotifications(in: system)
        app.terminate()
        app.launch()
        _ = showPage("journal", in: app)
        app.buttons["quickWater"].firstMatch.tap()
        let until = Date.now.addingTimeInterval(4)
        while Date.now < until {
            if allowCalmWatchNotifications(in: system) { break }
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.25))
        }
        openAlertSettings(in: app)
        reminders.tap()
        let next = app.staticTexts["hydrationNext"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 8), app.debugDescription)
        let planned = next.label
        capture("Reminder")
        app.terminate()
        app.launch()
        openAlertSettings(in: app)
        reminders.tap()
        XCTAssertTrue(next.wait(for: \.label, toEqual: planned, timeout: 8))
    }

    func testRefreshAndQuickWaterUndo() throws {
        let app = XCUIApplication()
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        app.launchEnvironment["ZHIXI_TEST_SLEEP"] = "complete"
        app.launchArguments += ["-AppleLocale", "zh_CN", "-signalKind", "hrv", "-journal.dailyDrinkGoalML", "2000"]
        app.launch()
        let refresh = app.buttons["refreshReading"].firstMatch
        let reading = app.buttons["reading"].firstMatch
        XCTAssertTrue(reading.waitForExistence(timeout: 8))
        XCTAssertFalse(refresh.exists)
        let measurement = try XCTUnwrap(reading.value as? String)
        XCTAssertTrue(measurement.contains("54.2"))
        capture("HRV")
        reading.tap()
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        scrollTo(refresh, in: app)
        refresh.tap()
        XCTAssertTrue(refresh.wait(for: \.label, toEqual: "暂无新读数", timeout: 4), refresh.debugDescription)
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertEqual(reading.value as? String, measurement)
        let drinks = showPage("journal", in: app)
        let before = try XCTUnwrap(drinks.value as? String)
        let quick = app.buttons["quickWater"].firstMatch
        XCTAssertTrue(quick.isHittable)
        XCTAssertEqual(quick.label, "记录 300 毫升水")
        let previous = try XCTUnwrap(Int(before.prefix(while: { $0 != "m" }).filter { $0.isNumber }))
        // Keep screenshot capture and polling outside the six-second undo window.
        capture("Water")
        let undo = app.buttons["undoDrink"].firstMatch
        quick.tap()
        _ = allowCalmWatchNotifications(in: XCUIApplication(bundleIdentifier: "com.apple.Carousel"))
        let recorded = drinks.value as? String
        undo.tap()
        XCTAssertTrue(recorded?.hasPrefix("今日饮用 \((previous + 300).formatted()) mL") == true)
        XCTAssertTrue(quick.waitForExistence(timeout: 3))
        XCTAssertEqual(drinks.value as? String, before)
        _ = showPage("recovery", in: app)
        capture("Sleep")
    }

    func testSleepDisplaysSixMeasuredComponents() {
        let app = openSleep(fixture: "complete")
        let all = app.descendants(matching: .any)
        XCTAssertEqual(all["sleepScoreValue"].firstMatch.value as? String, "92 分")
        capture("SleepDetail")
        XCTAssertEqual(all["sleepDuration"].firstMatch.value as? String, "7小时50分")
        for (id, expected) in [("awake", "10分钟"), ("rem", "2小时"), ("deep", "1小时20分"), ("core", "4小时30分")] {
            let stage = all["sleepStage-\(id)"].firstMatch
            scrollTo(stage, in: app)
            XCTAssertEqual(stage.value as? String, expected)
        }
        let details = app.buttons["sleepScoreDetails"]
        scrollTo(details, in: app)
        details.tap()
        for (id, expected) in [
            ("duration", "8小时，100 分"), ("longInterruptions", "10分钟，83 分"),
            ("continuity", "4.0 / 5，75 分"), ("actualSleep", "97.9%，98 分"),
            ("rem", "25%，100 分"), ("deep", "16.7%，98 分")
        ] {
            let row = all["sleepMetric-\(id)"].firstMatch
            scrollTo(row, in: app)
            XCTAssertTrue((row.value as? String)?.hasPrefix(expected) == true, "\(row.value ?? "")")
        }
    }

    func testSleepWithOnlyDurationShowsNoOverallScore() {
        let app = openSleep(fixture: "partial")
        let all = app.descendants(matching: .any)
        XCTAssertEqual(all["sleepScoreValue"].firstMatch.value as? String, "暂无总分")
        XCTAssertEqual(all["sleepDuration"].firstMatch.value as? String, "7小时")
        let details = app.buttons["sleepScoreDetails"]
        scrollTo(details, in: app)
        details.tap()
        let duration = all["sleepMetric-duration"].firstMatch
        scrollTo(duration, in: app)
        XCTAssertTrue((duration.value as? String)?.hasPrefix("7小时，88 分") == true)
        for id in ["longInterruptions", "continuity", "actualSleep", "rem", "deep"] {
            let row = all["sleepMetric-\(id)"].firstMatch
            scrollTo(row, in: app)
            XCTAssertTrue((row.value as? String)?.hasPrefix("资料不足，未评分") == true)
        }
    }

    func testDrinkSelectionRecordsVolumeAndRetainsDailyGoal() throws {
        let app = XCUIApplication()
        app.launch()
        openAlertSettings(in: app)
        let goal = app.buttons["dailyGoal"]
        scrollTo(goal, in: app)
        goal.tap()
        let chooseGoal = app.buttons["drinkGoal2000"]
        scrollTo(chooseGoal, in: app)
        chooseGoal.tap()

        func openDrinks() {
            app.terminate()
            app.launch()
            showPage("journal", in: app).tap()
        }
        openDrinks()
        let today = app.descendants(matching: .any)["drinkToday"].firstMatch
        let save = app.buttons["saveJournalEntry"]
        scrollTo(save, in: app)
        let previousAmount: Int
        if today.exists {
            let value = try XCTUnwrap(today.value as? String)
            previousAmount = try XCTUnwrap(Int(value.prefix(while: { $0.isNumber })))
        } else {
            previousAmount = 0
        }
        let picker = app.descendants(matching: .any)["drinkKind"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(save.label, "记录 300 毫升茶")
        capture("DrinkChoice")
        let volume = app.buttons["drinkVolume"]
        scrollTo(volume, in: app)
        XCTAssertEqual(volume.label, "摄入量 300 毫升")
        volume.tap()
        XCTAssertTrue(app.buttons["drinkVolume300"].waitForExistence(timeout: 5))
        let amount = app.buttons["drinkVolume350"]
        scrollTo(amount, in: app)
        amount.tap()
        scrollTo(save, in: app)
        save.tap()
        _ = allowCalmWatchNotifications(in: XCUIApplication(bundleIdentifier: "com.apple.Carousel"))
        let expected = "\(previousAmount + 350) mL，每日目标 2000 mL"
        scrollTo(today, in: app)
        XCTAssertEqual(today.value as? String, expected)
        app.navigationBars["饮水"].buttons.firstMatch.tap()
        let preview = app.buttons["journal"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let total = (previousAmount + 350).formatted()
        XCTAssertTrue((preview.value as? String)?.contains("今日饮用 \(total) mL") == true)
        openDrinks()
        scrollTo(today, in: app)
        XCTAssertEqual(today.value as? String, expected)
    }

    func testDailyWaterReminderPersistsAndCanBeTurnedOff() {
        let app = XCUIApplication()
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        func openReminder() -> XCUIElement {
            app.launch()
            openAlertSettings(in: app)
            let reminder = app.buttons["drinkReminders"]
            scrollTo(reminder, in: app)
            reminder.tap()
            let toggle = app.descendants(matching: .any)["hydrationEnabled"].firstMatch
            scrollTo(toggle, in: app)
            XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 15))
            return toggle
        }
        let toggle = openReminder()
        if toggle.value as? String != "1" { toggle.tap() }
        let deadline = Date().addingTimeInterval(12)
        while toggle.value as? String != "1" && Date() < deadline {
            if !allowCalmWatchNotifications(in: system) {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
        }
        XCTAssertEqual(toggle.value as? String, "1", app.debugDescription)
        let interval = app.buttons["hydrationInterval"]
        let displayedInterval = interval.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " 分钟")).firstMatch
        scrollTo(interval, in: app)
        XCTAssertTrue(displayedInterval.exists)
        let originalInterval = displayedInterval.label
        let newInterval = originalInterval == "60 分钟" ? "120 分钟" : "60 分钟"
        func chooseInterval(_ value: String) {
            scrollTo(interval, in: app)
            interval.tap()
            let option = app.buttons[value]
            scrollTo(option, in: app)
            option.tap()
        }
        chooseInterval(newInterval)
        app.terminate()
        let restored = openReminder()
        XCTAssertEqual(restored.value as? String, "1")
        scrollTo(interval, in: app)
        XCTAssertEqual(displayedInterval.label, newInterval)
        chooseInterval(originalInterval)
        XCTAssertTrue(displayedInterval.wait(for: \.label, toEqual: originalInterval, timeout: 15))
        app.terminate()
        let enabled = openReminder()
        enabled.tap()
        waitForOff(enabled, timeout: 15)
        app.terminate()
        XCTAssertEqual(openReminder().value as? String, "0")
    }

    private func openAlertSettings(in app: XCUIApplication) {
        _ = allowCalmWatchNotifications(in: XCUIApplication(bundleIdentifier: "com.apple.Carousel"))
        let settings = app.buttons["settings"].firstMatch
        scrollTo(settings, in: app)
        settings.tap()
    }

    func testPressureAlertSwitchPersistsIndependentlyOfDashboardSignal() {
        let app = XCUIApplication()
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        app.launchEnvironment["ZHIXI_TEST_PULSE"] = "available"
        let toggle = app.descendants(matching: .any)["pressureAlerts"].firstMatch
        func open(_ source: String) {
            app.launchArguments = ["-signalKind", source, "-AppleLocale", "zh_CN"]
            app.launch()
            XCTAssertTrue(app.buttons["settings"].firstMatch.waitForExistence(timeout: 8))
            openAlertSettings(in: app)
            scrollTo(toggle, in: app)
            // A sliver at the bottom edge can report as hittable before the switch is visible.
            if toggle.frame.midY > app.frame.height * 0.7 {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.82))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.27))
                start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                scrollTo(toggle, in: app)
            }
            XCTAssertTrue(toggle.label.contains("压力偏高提醒"))
        }
        open("hrv")
        if toggle.value as? String == "1" {
            toggle.tap()
            waitForOff(toggle)
        }
        let footer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "实测 HRV")).firstMatch
        scrollTo(footer, in: app)
        XCTAssertTrue(footer.label.contains("实测 HRV"))
        scrollTo(toggle, in: app)
        capture("PressureAlerts")
        toggle.tap()
        acceptWatchPermissions(untilEnabled: toggle)
        XCTAssertEqual(toggle.value as? String, "1", app.debugDescription)
        app.terminate()
        open("restingHeartRate")
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.descendants(matching: .any)["pressureInterval"].firstMatch.waitForExistence(timeout: 5))
        toggle.tap()
        waitForOff(toggle)
        app.terminate()
        open("quietHeartRate")
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.descendants(matching: .any)["pressureInterval"].firstMatch.exists)
    }

    func testLowHRVControlIsAvailableAcrossDashboardSignals() {
        let app = XCUIApplication()
        app.launchEnvironment["ZHIXI_TEST_HRV"] = "week"
        for (signal, label) in [("hrv", "HRV"), ("quietHeartRate", "安静时心率"), ("restingHeartRate", "静息心率")] {
            app.launchArguments = ["-signalKind", signal]
            app.launch()
            XCTAssertTrue(app.buttons["reading"].label.contains(label), app.buttons["reading"].debugDescription)
            openAlertSettings(in: app)
            let lowHRV = app.descendants(matching: .any)["lowHRVAlerts"].firstMatch
            scrollTo(lowHRV, in: app)
            XCTAssertTrue(lowHRV.label.contains("低 HRV"))
            let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "任何首页模式")).firstMatch
            scrollTo(explanation, in: app)
            let trend = app.descendants(matching: .any)["trendAlerts"].firstMatch
            scrollTo(trend, in: app)
            XCTAssertTrue(trend.label.contains("读数偏离"))
            app.terminate()
        }
    }

    func testLowHRVCanBeEnabledAndDisabledAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-signalKind", "restingHeartRate"]
        app.launch()
        openAlertSettings(in: app)
        let lowHRV = app.descendants(matching: .any)["lowHRVAlerts"].firstMatch
        let trend = app.descendants(matching: .any)["trendAlerts"].firstMatch
        scrollTo(trend, in: app)
        let originalTrend = trend.value as? String
        XCTAssertNotNil(originalTrend)
        scrollTo(lowHRV, in: app)
        if lowHRV.value as? String == "1" {
            lowHRV.tap()
            waitForOff(lowHRV)
        }
        lowHRV.tap()
        acceptWatchPermissions(untilEnabled: lowHRV)
        XCTAssertEqual(lowHRV.value as? String, "1", app.debugDescription)

        app.terminate()
        app.launch()
        openAlertSettings(in: app)
        scrollTo(lowHRV, in: app)
        XCTAssertEqual(lowHRV.value as? String, "1")
        lowHRV.tap()
        waitForOff(lowHRV)
        app.terminate()
        app.launch()
        openAlertSettings(in: app)
        scrollTo(lowHRV, in: app)
        XCTAssertEqual(lowHRV.value as? String, "0")
        scrollTo(trend, in: app)
        XCTAssertEqual(trend.value as? String, originalTrend)
    }

    private func waitForOff(_ toggle: XCUIElement, timeout: TimeInterval = 6) {
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [off], timeout: timeout), .completed)
    }

    private func allowCalmWatchNotifications(in system: XCUIApplication) -> Bool {
        let prompt = system.alerts.containing(NSPredicate(format:
            "label CONTAINS %@ AND (label CONTAINS[c] %@ OR label CONTAINS %@)", "知息", "notification", "通知"
        )).firstMatch
        let allow = prompt.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "允许"])).firstMatch
        guard allow.exists && allow.isHittable else { return false }
        allow.tap()
        return true
    }

    private func acceptWatchPermissions(untilEnabled toggle: XCUIElement) {
        let watchSystem = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        let review = watchSystem.buttons["UIA.Health.WatchAuthSheet.ReviewButton"]
        let readHRV = watchSystem.cells["UIA.Health.WatchAuthSheet.SwitchCellALL_REQUESTED_DATA"]
            .switches.firstMatch
        let done = watchSystem.cells["UIA.Health.WatchAuthSheet.ConfigureCell.Button"]
        let historyOption = watchSystem.cells.matching(NSPredicate(format:
            "label BEGINSWITH %@ OR label BEGINSWITH[c] %@", "所有已记录的数据", "All Recorded Data"
        )).firstMatch
        let confirmHistory = watchSystem.cells["UIA.Health.WatchAuthSheet.TimeBoundedDone.Button"]
        var selectedHistory = false
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            if allowCalmWatchNotifications(in: watchSystem) { continue }
            if toggle.exists && (toggle.elementType == .button || toggle.value as? String == "1") { return }
            if review.exists && review.isHittable {
                review.tap()
                continue
            }
            if readHRV.exists && readHRV.value as? String == "0" {
                if readHRV.isHittable {
                    readHRV.tap()
                } else if readHRV.frame.midY < watchSystem.frame.midY {
                    watchSystem.alerts.firstMatch.swipeDown()
                } else {
                    watchSystem.alerts.firstMatch.swipeUp()
                }
                continue
            }
            if done.exists && done.isHittable {
                done.tap()
                continue
            }
            if !selectedHistory && historyOption.exists && historyOption.isHittable {
                historyOption.tap()
                selectedHistory = true
                continue
            }
            if selectedHistory && confirmHistory.exists && confirmHistory.isHittable {
                confirmHistory.tap()
                continue
            }
            if watchSystem.alerts.firstMatch.exists {
                watchSystem.alerts.firstMatch.swipeUp()
                continue
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
    }
    #endif
}
