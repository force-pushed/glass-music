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
        playlistRow.tap()

        let song = UITestSupport.element(app, "song-netease--1")
        XCTAssertTrue(song.waitForExistence(timeout: 15), "歌单里没有演示歌曲行")
        song.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let miniPlayer = UITestSupport.element(app, "mini-player")
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "点歌后没有出现迷你播放器")
        UITestSupport.snapshot(app, name: "demo-library-playing", test: self)

        // iOS 26 的底部配件迷你播放器在 XCUITest 中偶发报告零尺寸 accessibility frame，
        // isHittable / tap() 都会失败；直接点击底栏配件所在位置更稳定。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86)).tap()
        let title = app.staticTexts["晨光"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "播放页没有显示歌曲标题")
        sleep(2)
        UITestSupport.snapshot(app, name: "demo-player", test: self)

        let cover = app.buttons["player-artwork"].firstMatch
        let smallCover = app.buttons["lyrics-artwork"].firstMatch
        if smallCover.exists { smallCover.tap() }
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        cover.tap()
        XCTAssertTrue(smallCover.waitForExistence(timeout: 5))
        smallCover.tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        app.buttons["player-close"].firstMatch.tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5))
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
        search.tap()
        search.typeText("crossfade")
        let toggle = app.switches["smart-transition"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let original = try XCTUnwrap(toggle.value as? String)
        toggle.tap()
        XCTAssertNotEqual(toggle.value as? String, original)
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, original)
        app.buttons["settings-back"].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }
}
