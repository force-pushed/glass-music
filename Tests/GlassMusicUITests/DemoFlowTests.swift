import XCTest

/// 演示模式下的播放链路：音乐库 → 演示歌单 → 点歌 → 迷你播放器 → 播放页。
final class DemoFlowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPlayDemoSongFromLocalPlaylist() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-glass.coverPlayerStyle", "classic"]
        UITestSupport.launchDemo(app)

        let libraryTab = app.tabBars.buttons["音乐库"].firstMatch
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 15), "没有找到「音乐库」Tab")
        libraryTab.tap()

        let playlistRow = app.staticTexts["演示歌单"].firstMatch
        XCTAssertTrue(playlistRow.waitForExistence(timeout: 15), "音乐库里没有「演示歌单」")
        UITestSupport.snapshot(app, name: "redesign-library", test: self)
        playlistRow.tap()

        let song = UITestSupport.element(app, "song-netease--1")
        XCTAssertTrue(song.waitForExistence(timeout: 15), "歌单里没有演示歌曲行")
        UITestSupport.snapshot(app, name: "redesign-playlist", test: self)
        song.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let opened = UITestSupport.openDemoPlayer(app, waitingFor: "player-close", test: self,
                                                  librarySnapshot: "demo-library-playing")
        UITestSupport.snapshot(app, name: "demo-player", test: self)
        XCTAssertTrue(opened, "未能从迷你播放器进入全屏播放页")

        let cover = app.buttons["player-artwork"].firstMatch
        let smallCover = app.buttons["lyrics-artwork"].firstMatch
        if smallCover.exists { smallCover.tap() }
        XCTAssertTrue(cover.waitForExistence(timeout: 12))
        cover.tap()
        XCTAssertTrue(smallCover.waitForExistence(timeout: 12))
        UITestSupport.snapshot(app, name: "demo-lyrics", test: self)
        smallCover.tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 12))

        let queue = app.buttons["player-queue"].firstMatch
        XCTAssertTrue(queue.waitForExistence(timeout: 8))
        queue.tap()
        let queueDone = app.buttons["queue-close"].firstMatch
        XCTAssertTrue(queueDone.waitForExistence(timeout: 8))
        UITestSupport.snapshot(app, name: "redesign-queue", test: self)
        queueDone.tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 12))
        app.buttons["player-close"].firstMatch.tap()
        XCTAssertTrue(UITestSupport.element(app, "mini-player").waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["player-close"].firstMatch.exists)
    }

    func testTabSwitchesLeaveProfileComponentsReachable() throws {
        let app = XCUIApplication()
        UITestSupport.launchDemo(app)
        let firstTab = app.tabBars.buttons["主页"].firstMatch
        XCTAssertTrue(firstTab.waitForExistence(timeout: 15))
        firstTab.tap()
        Thread.sleep(forTimeInterval: 1.2)
        UITestSupport.snapshot(app, name: "redesign-discover", test: self)
        for tab in ["搜索", "音乐库", "我的"] {
            let button = app.tabBars.buttons[tab].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            button.tap()
            if tab == "搜索" {
                // Allow the existing configurable tab transition to settle.
                Thread.sleep(forTimeInterval: 1.2)
                let featured = app.buttons["search-featured-trending"].firstMatch
                XCTAssertTrue(featured.waitForExistence(timeout: 10))
                UITestSupport.snapshot(app, name: "redesign-search", test: self)
                featured.tap()
                let result = UITestSupport.element(app, "song-netease--1")
                XCTAssertTrue(result.waitForExistence(timeout: 10), "热搜入口应打开真实演示歌曲结果")
                UITestSupport.snapshot(app, name: "redesign-search-results", test: self)
            }
        }

        let settings = app.buttons["profile-settings-button"].firstMatch
        let favorites = app.buttons["profile-entry-favorites"].firstMatch
        let history = app.buttons["profile-entry-history"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        XCTAssertTrue(favorites.waitForExistence(timeout: 8))
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        XCTAssertTrue(settings.isHittable)

        app.tabBars.buttons["我的"].firstMatch.tap()
        XCTAssertTrue(settings.isHittable, "重复点击选中的标签不应破坏部件交互")
        UITestSupport.snapshot(app, name: "demo-staggered-profile", test: self)
    }

    func testAnimationRateDefaultsToHalfAndPersists() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestResetMotionRate"]
        UITestSupport.launchDemo(app)
        app.launchArguments.removeAll { $0 == "-UITestResetMotionRate" }
        let profile = app.tabBars.buttons["我的"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        let settings = app.buttons["profile-settings-button"].firstMatch

        func openRateSettings(fromCategory: Bool = false) -> XCUIElement {
            XCTAssertTrue(settings.waitForExistence(timeout: 8))
            settings.tap()
            let search = app.textFields["settings-search"].firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 8))
            if fromCategory {
                for category in ["appearance", "motion", "sound", "account", "data", "about"] {
                    XCTAssertTrue(app.buttons["settings-category-" + category].firstMatch.waitForExistence(timeout: 8))
                }
                UITestSupport.snapshot(app, name: "demo-settings-categories", test: self)
                let motion = app.buttons["settings-category-motion"].firstMatch
                XCTAssertTrue(motion.isHittable)
                motion.tap()
            } else {
                search.tap()
                search.typeText("animation speed")
            }
            let slider = app.sliders["motion-rate"].firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 8))
            return slider
        }

        let slider = openRateSettings(fromCategory: true)
        let displayedRate = app.staticTexts["motion-rate-value"].firstMatch
        XCTAssertTrue(displayedRate.waitForExistence(timeout: 5))
        XCTAssertEqual(displayedRate.label, "0.5×")
        XCTAssertFalse(app.buttons["motion-rate-reset"].exists)
        XCTAssertFalse(app.buttons["预览动画"].exists)
        XCTAssertFalse(app.staticTexts["调整页面切换、底栏回弹和播放器动效，音乐播放速度不变。"].exists)
        XCTAssertTrue(slider.isHittable)

        // iOS 滑块的拇指边距随系统样式变化；模拟真实拖动而不依赖像素恰好命中 2.0×。
        // 倍率上限另由 MotionRate 单测验证，这里验证非默认倍率与重启持久化。
        for origin in [CGFloat(0.14), 0.12, 0.18] {
            if displayedRate.label != "0.5×" { break }
            let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: origin, dy: 0.5))
            let target = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.5))
            thumb.press(forDuration: 0.15, thenDragTo: target)
            let changed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label != %@", "0.5×"), object: displayedRate)
            if XCTWaiter.wait(for: [changed], timeout: 4) == .completed { break }
        }
        UITestSupport.snapshot(app, name: "demo-animation-rate", test: self)
        let selectedRate = displayedRate.label
        let selectedNumber = try XCTUnwrap(Double(selectedRate.replacingOccurrences(of: "×", with: "")))
        XCTAssertGreaterThan(selectedNumber, 0.5, "向右拖动应增大动画倍率，实际为 \(selectedRate)")
        XCTAssertLessThanOrEqual(selectedNumber, 2)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        _ = openRateSettings()
        XCTAssertTrue(displayedRate.waitForExistence(timeout: 5))
        XCTAssertEqual(displayedRate.label, selectedRate, "重启应用后应保留实际选择的倍率")
        XCTAssertFalse(app.buttons["motion-rate-reset"].exists)
    }

    func testChoosePageTransitionAndSwitchActualTabs() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-glass.themeMode", "dark"]
        UITestSupport.launchDemo(app)
        let profile = app.tabBars.buttons["我的"].firstMatch
        let settings = app.buttons["profile-settings-button"].firstMatch

        func openOptions() {
            XCTAssertTrue(profile.waitForExistence(timeout: 15))
            profile.tap()
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
            let search = app.textFields["settings-search"].firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText("page transition")
            // Dismiss the software keyboard before checking option buttons.
            app.staticTexts["页面切换动画"].firstMatch.tap()
        }

        openOptions()
        let current = app.staticTexts["page-transition-current"].firstMatch
        let cover = app.buttons["page-transition-cover"].firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        XCTAssertTrue(cover.waitForExistence(timeout: 10))
        UITestSupport.snapshot(app, name: "redesign-settings-dark-motion", test: self)
        if !cover.isHittable { app.swipeUp() }
        cover.tap()
        XCTAssertEqual(current.label, "压过来")
        let back = app.buttons["settings-back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()

        // Exercise the actual selected page path rather than a preview alone.
        for tab in ["搜索", "音乐库", "我的"] {
            let button = app.tabBars.buttons[tab].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: settings)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 6), .completed)
        profile.tap()
        XCTAssertTrue(settings.isHittable)
        UITestSupport.snapshot(app, name: "demo-page-transition-profile", test: self)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        openOptions()
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        XCTAssertEqual(current.label, "压过来")
        let stagger = app.buttons["page-transition-stagger"].firstMatch
        XCTAssertTrue(stagger.waitForExistence(timeout: 10))
        if !stagger.isHittable { app.swipeUp() }
        stagger.tap()
        XCTAssertEqual(current.label, "部件依次滑入")
    }

    func testSearchAndToggleSmartTransition() throws {
        let app = XCUIApplication()
        UITestSupport.launchDemo(app)
        let profile = app.tabBars.buttons["我的"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        let settings = app.buttons["profile-settings-button"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let search = app.textFields["settings-search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        let appearance = app.buttons["settings-category-appearance"].firstMatch
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        appearance.tap()
        app.buttons["settings-back"].firstMatch.tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 5), "分类返回应停留在设置主页")
        appearance.tap()
        search.tap()
        search.typeText("crossfade")
        let toggle = app.switches["smart-transition"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        UITestSupport.snapshot(app, name: "demo-smart-transition", test: self)
        let original = try XCTUnwrap(toggle.value as? String)
        toggle.tap()
        XCTAssertNotEqual(toggle.value as? String, original)
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, original)
        app.buttons["settings-back"].firstMatch.tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        app.buttons["settings-back"].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }
}
