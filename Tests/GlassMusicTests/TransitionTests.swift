import XCTest
import SwiftUI
import UIKit
@testable import GlassMusic

final class TransitionTests: XCTestCase {
    func testPageTransitionStylesHaveStableUniquePersistenceValues() {
        let styles = PageTransitionStyle.allCases
        XCTAssertEqual(styles.count, 10)
        XCTAssertEqual(Set(styles.map(\.rawValue)).count, styles.count)
        XCTAssertEqual(Set(styles.map(\.title)).count, styles.count)
        XCTAssertEqual(PageTransitionStyle.resolve("missing"), .stagger)
        XCTAssertEqual(PageTransitionStyle.initial, .stagger)
        for style in styles {
            XCTAssertEqual(PageTransitionStyle.resolve(style.rawValue), style)
            XCTAssertEqual(style.duration(rate: 2), style.duration / 2, accuracy: 0.001)
            XCTAssertEqual(style.duration(rate: 0), style.duration / 0.3, accuracy: 0.001)
        }
    }

    func testPageTransitionMotionGeometryIsDistinctAndSettles() {
        let styles = PageTransitionStyle.allCases.filter { $0 != .stagger }
        var fingerprints: [[PageMotionFrame]] = []
        for style in styles {
            let entering = style.frame(progress: 0, direction: 1, outgoing: false)
            let settled = style.frame(progress: 1, direction: 1, outgoing: false)
            XCTAssertEqual(settled.x, 0)
            XCTAssertEqual(settled.y, 0)
            XCTAssertEqual(settled.scale, 1, accuracy: 0.001)
            XCTAssertEqual(settled.opacity, 1, accuracy: 0.001)
            XCTAssertEqual(settled.blur, 0)
            XCTAssertEqual(settled.reveal, 1)
            // Retract uses the outgoing layer, not the entering page.
            let outgoing = style.frame(progress: 0.5, direction: 1, outgoing: true)
            XCTAssertTrue(entering != PageMotionFrame() || outgoing != PageMotionFrame())
            fingerprints.append([style.frame(progress: 0.37, direction: 1, outgoing: false),
                                 style.frame(progress: 0.37, direction: 1, outgoing: true)])
            XCTAssertEqual(style.frame(progress: -1, direction: 1, outgoing: false), entering)
            XCTAssertEqual(style.frame(progress: .nan, direction: 1, outgoing: false), settled)
        }
        XCTAssertEqual(fingerprints.indices.filter { i in fingerprints[..<i].contains(fingerprints[i]) }.count, 0)
        XCTAssertEqual(PageTransitionStyle.adjacent.frame(progress: 0.4, direction: 1, outgoing: true).x, -0.4, accuracy: 0.001)
        XCTAssertEqual(PageTransitionStyle.adjacent.frame(progress: 0.4, direction: -1, outgoing: false).x, -0.6, accuracy: 0.001)
        XCTAssertEqual(PageTransitionStyle.cover.frame(progress: 0.4, direction: 1, outgoing: true).x, 0)
        XCTAssertTrue(PageTransitionStyle.retract.outgoingOnTop)
        XCTAssertLessThan(PageTransitionStyle.retract.frame(progress: 0.5, direction: 1, outgoing: true).scale, 1)
        XCTAssertTrue(PageTransitionStyle.reveal.outgoingOnTop)
        XCTAssertEqual(PageTransitionStyle.reveal.frame(progress: 0.5, direction: 1, outgoing: true).mask, .edgeOutside)
        XCTAssertTrue(PageTransitionStyle.diffuse.outgoingOnTop)
        XCTAssertEqual(PageTransitionStyle.diffuse.frame(progress: 0.5, direction: 1, outgoing: true).mask, .radialOutside)
        XCTAssertGreaterThan(PageTransitionStyle.blur.frame(progress: 0.5, direction: 1, outgoing: false).blur, 0)
    }

    func testOnlySnapshotUsesRevealMask() {
        for style in PageTransitionStyle.allCases {
            for hasOutgoing in [true, false] {
                for progress in [0.0, 0.5, 1.0] {
                    XCTAssertEqual(style.frame(progress: progress, direction: 1, outgoing: false,
                                               hasOutgoing: hasOutgoing).mask, .none)
                }
            }
        }
        let rect = CGRect(x: 0, y: 0, width: 100, height: 200)
        let leading = PageMotionMask(kind: .edgeOutside, reveal: 0.5, direction: 1).path(in: rect)
        XCTAssertFalse(leading.contains(CGPoint(x: 25, y: 100), eoFill: true))
        XCTAssertTrue(leading.contains(CGPoint(x: 75, y: 100), eoFill: true))
        let radial = PageMotionMask(kind: .radialOutside, reveal: 0.5, direction: 1).path(in: rect)
        XCTAssertFalse(radial.contains(CGPoint(x: 50, y: 100), eoFill: true))
        XCTAssertTrue(radial.contains(CGPoint(x: 5, y: 5), eoFill: true))
    }

    @MainActor
    func testIdleTabMotionPreservesNativeScrollSafeAreaGeometry() throws {
        // Artificial status/tab-bar insets let us compare the actual SwiftUI
        // ScrollView's UIKit geometry against an unmodified reference.
        func measure(modified: Bool) throws -> (CGRect, UIEdgeInsets, UIEdgeInsets) {
            let scroll = ScrollView { Color.red.frame(height: 1800) }
            let root = modified ? AnyView(scroll.tabForegroundTransition()) : AnyView(scroll)
            let host = UIHostingController(rootView: root)
            host.additionalSafeAreaInsets = UIEdgeInsets(top: 42, left: 0, bottom: 86, right: 0)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 600))
            window.rootViewController = host
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.view.layoutIfNeeded()
            func findScroll(_ view: UIView) -> UIScrollView? {
                if let scroll = view as? UIScrollView { return scroll }
                return view.subviews.compactMap(findScroll).first
            }
            let native = try XCTUnwrap(findScroll(host.view))
            return (native.convert(native.bounds, to: host.view), native.adjustedContentInset, host.view.safeAreaInsets)
        }
        let plain = try measure(modified: false)
        let decorated = try measure(modified: true)
        XCTAssertGreaterThan(plain.2.bottom, 0, "Test must exercise a real bottom safe area")
        XCTAssertGreaterThan(plain.2.top, 0, "Test must exercise a real top safe area")
        XCTAssertEqual(decorated.0.minY, plain.0.minY, accuracy: 1)
        XCTAssertEqual(decorated.0.maxY, plain.0.maxY, accuracy: 1)
        XCTAssertEqual(decorated.1.top, plain.1.top, accuracy: 1)
        XCTAssertEqual(decorated.1.bottom, plain.1.bottom, accuracy: 1)
    }

    func testPageTransitionAnchorHandlesOrderRTLAndBounds() {
        XCTAssertEqual(PageTransitionStyle.source(index: 0, count: 4, rightToLeft: false).x, 0.125)
        XCTAssertEqual(PageTransitionStyle.source(index: 0, count: 4, rightToLeft: true).x, 0.875)
        XCTAssertEqual(PageTransitionStyle.source(index: 99, count: 4, rightToLeft: false).x, 0.875)
        XCTAssertEqual(PageTransitionStyle.source(index: 0, count: 0, rightToLeft: false).x, 0.5)
    }

    func testCustomMotionRateBoundsAndDefault() {
        XCTAssertEqual(MotionRate.initial, 0.5)
        XCTAssertEqual(MotionRate.clamp(.nan), 0.5)
        XCTAssertEqual(MotionRate.clamp(0), 0.3)
        XCTAssertEqual(MotionRate.clamp(3), 2)
        XCTAssertEqual(MotionRate.clamp(1), 1)
        XCTAssertEqual(0.36 / MotionRate.clamp(0.6), 0.6, accuracy: 0.001)
    }

    func testQuietEndingStartsEarlierThanLoudEnding() {
        var energy = TransitionEnergy()
        XCTAssertEqual(energy.overlapSeconds, 1.6)
        energy.record(power: 0.08, seconds: 8)
        XCTAssertEqual(energy.overlapSeconds, 1.2, accuracy: 0.001)
        energy.record(power: 0, seconds: 0.04)
        XCTAssertEqual(energy.overlapSeconds, 1.2, accuracy: 0.001, "A brief gap should not trigger a long fade")
        energy.record(power: 0.00001, seconds: 1.5)
        XCTAssertEqual(energy.overlapSeconds, 3.8, accuracy: 0.001)
    }

    func testSilentOrInvalidSamplesUseFallback() {
        var energy = TransitionEnergy()
        energy.record(power: .nan, seconds: 5)
        energy.record(power: .infinity, seconds: 1)
        energy.record(power: -1, seconds: 10)
        energy.record(power: 0, seconds: 8)
        XCTAssertEqual(energy.overlapSeconds, 1.6)
    }

    func testWindowRespectsBothTracksAndRate() throws {
        let energy = TransitionEnergy()
        for rate in [0.5, 1.0, 1.75, 2.0] {
            let window = try XCTUnwrap(TransitionCurve.window(outgoing: 240, incoming: 110, rate: rate, energy: energy))
            XCTAssertEqual(window / rate, 1.6, accuracy: 0.001)
        }
        XCTAssertEqual(TransitionCurve.window(outgoing: 80, incoming: 10, rate: 2, energy: energy), 2)
        XCTAssertNil(TransitionCurve.window(outgoing: .nan, incoming: 50, rate: 1, energy: energy))
        XCTAssertNil(TransitionCurve.window(outgoing: 180, incoming: .infinity, rate: 1, energy: energy))
        XCTAssertNil(TransitionCurve.window(outgoing: 9, incoming: 180, rate: 1, energy: energy))
        XCTAssertNil(TransitionCurve.window(outgoing: 180, incoming: 9, rate: 1, energy: energy))
        XCTAssertNil(TransitionCurve.window(outgoing: 180, incoming: 80, rate: 0, energy: energy))
    }

    func testEqualPowerGainsAreMonotonicAndClamped() {
        var last = TransitionCurve.gains(progress: -1)
        XCTAssertEqual(last.outgoing, 1)
        XCTAssertEqual(last.incoming, 0)
        for step in 0...101 {
            let gains = TransitionCurve.gains(progress: Double(step) / 100)
            XCTAssertGreaterThanOrEqual(gains.incoming, last.incoming)
            XCTAssertLessThanOrEqual(gains.outgoing, last.outgoing)
            let power = gains.incoming * gains.incoming + gains.outgoing * gains.outgoing
            XCTAssertEqual(power, 1, accuracy: 0.00001)
            last = gains
        }
        XCTAssertEqual(last.incoming, 1)
        XCTAssertEqual(last.outgoing, 0, accuracy: 0.00001)
    }

    func testPageMotionTracksReorderedTabsAndIgnoresReselection() {
        let order: [RootTab] = [.profile, .library, .discover, .search]
        var change = TabPageChange()
        change.move(from: .discover, to: .library, tabs: order, rightToLeft: false)
        XCTAssertEqual(change.offset, -28)
        let previous = change
        change.move(from: .library, to: .library, tabs: order, rightToLeft: false)
        XCTAssertEqual(change, previous)
        change.move(from: .profile, to: .search, tabs: order, rightToLeft: false)
        XCTAssertEqual(change.offset, 46)
        change.move(from: .profile, to: .search, tabs: order, rightToLeft: true)
        XCTAssertEqual(change.offset, -46)
        XCTAssertEqual(change.sequence, 3)
    }

    func testTabComponentsStaggerByOrderAndMotionRate() {
        XCTAssertEqual(TabPageStagger.delay(order: -1, rate: 1), 0)
        XCTAssertEqual(TabPageStagger.delay(order: 0, rate: 1), 0)
        XCTAssertEqual(TabPageStagger.delay(order: 1, rate: 1), 0.055, accuracy: 0.0001)
        XCTAssertEqual(TabPageStagger.delay(order: 3, rate: 1), 0.165, accuracy: 0.0001)
        XCTAssertEqual(TabPageStagger.delay(order: 3, rate: 2), 0.0825, accuracy: 0.0001)
        XCTAssertEqual(TabPageStagger.delay(order: 3, rate: 0.3), 0.55, accuracy: 0.0001)
        XCTAssertEqual(TabPageStagger.delay(order: 999, rate: 1),
                       TabPageStagger.delay(order: 5, rate: 1))
        XCTAssertEqual(TabPageStagger.delay(order: 3, rate: .nan),
                       TabPageStagger.delay(order: 3, rate: MotionRate.initial))
        // 已耗时部分从错峰延迟中扣除，而不是各板块单独从零开始。
        XCTAssertEqual(TabPageStagger.wait(order: 3, rate: 1, elapsed: 0.05), 0.115, accuracy: 0.0001)
        XCTAssertEqual(TabPageStagger.wait(order: 0, rate: 1, elapsed: 1), 0.016, accuracy: 0.0001)
    }

    func testTabEntranceExpiresAndReselectionDoesNotRestart() {
        let tabs: [RootTab] = [.discover, .search, .library, .profile]
        var change = TabPageChange()
        XCTAssertFalse(change.isFresh(at: 0))

        change.move(from: .discover, to: .search, tabs: tabs, rightToLeft: false, now: 100)
        XCTAssertTrue(change.isFresh(at: 100.01))
        XCTAssertFalse(change.isFresh(at: 100.21), "晚创建的板块不重播旧动效")
        let original = change
        change.move(from: .search, to: .search, tabs: tabs, rightToLeft: false, now: 100.10)
        XCTAssertEqual(change, original, "重复选中不重置错峰时钟")

        change.move(from: .search, to: .profile, tabs: tabs, rightToLeft: true, now: 100.15)
        XCTAssertEqual(change.sequence, original.sequence + 1)
        XCTAssertEqual(change.offset, -37)
        XCTAssertEqual(change.startedAt, 100.15, accuracy: 0.0001)
        XCTAssertTrue(change.isFresh(at: 100.25), "快速切换启动独立的新序列")
        XCTAssertFalse(original.isFresh(at: 100.25))
    }

    func testTabPreviewClampsToVisibleCenters() {
        for cell in [CGFloat(64), 80, 102] {
            XCTAssertEqual(TabBarMotion.position(x: -40, cell: cell, count: 4), 0)
            XCTAssertEqual(TabBarMotion.position(x: 4 * cell + 20, cell: cell, count: 4), 3)
            for index in 0..<4 {
                let x = (CGFloat(index) + 0.5) * cell
                XCTAssertEqual(TabBarMotion.position(x: x, cell: cell, count: 4), CGFloat(index))
            }
        }
        XCTAssertEqual(TabBarMotion.position(x: 30, cell: 0, count: 0), 0)
    }

    func testTabHighlightReturnsToRestAfterLongAndReverseMoves() {
        XCTAssertEqual(TabBarMotion.stretch(position: 2, from: 2, to: 2), 0)
        XCTAssertEqual(TabBarMotion.stretch(position: 0, from: 0, to: 3), 0)
        XCTAssertEqual(TabBarMotion.stretch(position: 3.1, from: 0, to: 3), 0)
        XCTAssertEqual(TabBarMotion.stretch(position: 1.5, from: 0, to: 3), 0.34, accuracy: 0.001)
        XCTAssertEqual(TabBarMotion.stretch(position: 1.5, from: 3, to: 0), 0.34, accuracy: 0.001)
        XCTAssertEqual(TabBarMotion.stretch(position: 0, from: 3, to: 0), 0)
    }

    func testTrackSwipeRejectsEdgesVerticalDragsAndReversedFlicks() {
        let horizontal = CGSize(width: 85, height: 9)
        let vertical = CGSize(width: -95, height: 125)
        XCTAssertFalse(TrackSwipe.startsHorizontally(at: 30, width: 390, translation: horizontal))
        XCTAssertFalse(TrackSwipe.startsHorizontally(at: 360, width: 390, translation: horizontal))
        XCTAssertFalse(TrackSwipe.startsHorizontally(at: 160, width: 390, translation: vertical))
        XCTAssertNil(TrackSwipe.direction(translation: vertical, projectedX: -220, width: 390))
        let flick = CGSize(width: -34, height: 4)
        XCTAssertNil(TrackSwipe.direction(translation: flick, projectedX: 250, width: 390))
        XCTAssertNil(TrackSwipe.direction(translation: flick, projectedX: -60, width: 390))
        XCTAssertEqual(TrackSwipe.direction(translation: flick, projectedX: -250, width: 390), .next)
        XCTAssertEqual(TrackSwipe.direction(translation: horizontal, projectedX: 90, width: 390), .previous)
        XCTAssertLessThan(abs(TrackSwipe.offset(for: -450, width: 390)), 390 * 0.32)
    }
}
