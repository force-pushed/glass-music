import XCTest

/// UI 测试公共工具：以演示模式启动 App，并把截图同时写入 xcresult 附件与指定目录。
enum UITestSupport {
    static var screenshotDirectory: String {
        ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    }

    /// 演示模式启动：注入本地演示歌曲，不联网、不登录。
    static func launchDemo(_ app: XCUIApplication) {
        app.launchArguments += ["-UITestMode"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 未在 30 秒内进入前台")
    }

    /// 保存截图：附件（xcresult）+ 文件（CI 通过 TEST_RUNNER_SCREENSHOT_DIR 收集）。
    static func snapshot(_ app: XCUIApplication, name: String, test: XCTestCase, file: StaticString = #filePath, line: UInt = #line) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)

        let dir = URL(fileURLWithPath: screenshotDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try shot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        } catch {
            // 写文件失败不影响测试结论（xcresult 里仍有附件）
            print("screenshot \(name) not written: \(error)")
        }
    }

    /// 从本地歌单点歌后，半屏歌单仍盖着底栏。先收起面板，再通过全屏独有的控件确认打开成功。
    static func openDemoPlayer(_ app: XCUIApplication, waitingFor identifier: String,
                               test: XCTestCase, librarySnapshot: String? = nil) -> Bool {
        let done = app.buttons["完成"].firstMatch
        guard done.waitForExistence(timeout: 8) else { return false }
        done.tap()
        let mini = element(app, "mini-player")
        guard mini.waitForExistence(timeout: 20) else { return false }
        if let librarySnapshot {
            snapshot(app, name: librarySnapshot, test: test)
        }
        let destination = element(app, identifier)
        if mini.isHittable, !mini.frame.isEmpty, app.frame.contains(mini.frame) {
            mini.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.5)).tap()
            if destination.waitForExistence(timeout: 10) { return true }
        }
        // iOS 26+ 的 tab accessory 在 XCUITest 里可能上报零尺寸。避开右侧播放、下一首按钮。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.86)).tap()
        return destination.waitForExistence(timeout: 12)
    }

    static func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
