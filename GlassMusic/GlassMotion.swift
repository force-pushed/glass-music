import SwiftUI
import Foundation

/// 只缩放界面动画的时间轴，不修改手势采样、音频速度和交叉淡化。
@propertyWrapper
struct MotionRate: DynamicProperty {
    static let key = "glass.motion.rate"
    static let initial = 0.8
    static let range = 0.3...2.0

    @AppStorage(MotionRate.key) private var stored = MotionRate.initial
    var wrappedValue: Double { Self.clamp(stored) }

    static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : initial
    }
}

/// 避免对整个 TabView 或整个播放页附加动画。每个过渡只改变自己的图层。
enum GlassMotion {
    static let tab = Animation.timingCurve(0.18, 0.82, 0.24, 1, duration: 0.36)
    static let panel = Animation.timingCurve(0.22, 0.8, 0.24, 1, duration: 0.36)
    static let settle = Animation.spring(response: 0.34, dampingFraction: 0.88)
    static let track = Animation.timingCurve(0.2, 0.76, 0.24, 1, duration: 0.32)

    static func usesZoom(reduceMotion: Bool) -> Bool {
        if #available(iOS 18, *) { return !reduceMotion }
        return false
    }
}

/// 控制栏和背景不参与页面替换。封面轻退，歌词从下方短距离进入，返回时沿原路退出。
struct PlayerPages<Album: View, Lyrics: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var motionRate
    let showLyrics: Bool
    @ViewBuilder var album: () -> Album
    @ViewBuilder var lyrics: () -> Lyrics

    var body: some View {
        ZStack {
            if showLyrics {
                lyrics()
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 18)))
            } else {
                album()
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -10)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : GlassMotion.panel.speed(motionRate), value: showLyrics)
    }
}

enum GlassZoomID: Hashable {
    case nowPlaying, settings, fonts, daily
    case chart(SongSource, Int)
    case playlist(SongSource, Int)
}

extension View {
    @ViewBuilder
    func glassZoomSource(_ surface: GlassZoomID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            matchedTransitionSource(id: surface, in: namespace)
        } else {
            self
        }
    }

    func glassZoomDestination(_ surface: GlassZoomID, in namespace: Namespace.ID) -> some View {
        modifier(GlassZoomDestination(surface: surface, namespace: namespace))
    }
}

private struct GlassZoomDestination: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let surface: GlassZoomID
    let namespace: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *), !reduceMotion {
            content.navigationTransition(.zoom(sourceID: surface, in: namespace))
        } else {
            content
        }
    }
}

/// 每次真正切换才产生一个新序号。回到前台、收起播放器和调整标签顺序都不会重播。
struct TabPageChange: Equatable {
    var sequence = 0
    var offset: CGFloat = 0
    var startedAt: TimeInterval = 0

    mutating func move(from: RootTab, to: RootTab, tabs: [RootTab], rightToLeft: Bool,
                       now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let start = tabs.firstIndex(of: from), let end = tabs.firstIndex(of: to), start != end else { return }
        sequence &+= 1
        startedAt = now
        let distance = min(46, 28 + CGFloat(abs(end - start) - 1) * 9)
        offset = (end > start) != rightToLeft ? distance : -distance
    }

    /// 懒加载、返回导航页和切换后才出现的数据不应再播放旧的标签动效。
    func isFresh(at now: TimeInterval) -> Bool {
        let elapsed = now - startedAt
        return sequence != 0 && elapsed >= 0 && elapsed <= TabPageStagger.mountGrace
    }
}

private struct TabPageChangeKey: EnvironmentKey {
    static let defaultValue = TabPageChange()
}

extension EnvironmentValues {
    var tabPageChange: TabPageChange {
        get { self[TabPageChangeKey.self] }
        set { self[TabPageChangeKey.self] = newValue }
    }
}

/// 按部件顺序错峰，而不是让整个页面（含滚动容器）一起位移。
enum TabPageStagger {
    static let interval: TimeInterval = 0.055
    static let maximumOrder = 5
    static let mountGrace: TimeInterval = 0.20
    private static let minimumWait: TimeInterval = 0.016

    static func delay(order: Int, rate: Double) -> TimeInterval {
        Double(min(max(0, order), maximumOrder)) * interval / MotionRate.clamp(rate)
    }

    /// 与同一选页时刻对齐；避免较晚创建的部件重新从自己的计时器开始。
    static func wait(order: Int, rate: Double, elapsed: TimeInterval) -> TimeInterval {
        max(minimumWait, delay(order: order, rate: rate) - max(0, elapsed))
    }
}

extension View {
    func tabComponentEntrance(_ order: Int) -> some View {
        modifier(TabComponentEntrance(order: order))
    }
}

/// 只给实际布局中的板块一条短程位移。任务随标签序号取消，不改变视图身份。
private struct TabComponentEntrance: ViewModifier {
    @Environment(\.tabPageChange) private var change
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var motionRate
    @State private var presented = 0
    @State private var pending = 0
    let order: Int

    private struct TaskKey: Equatable {
        let sequence: Int
        let reduceMotion: Bool
    }

    func body(content: Content) -> some View {
        let entering = !reduceMotion && change.sequence != 0 && change.sequence != presented
            && (pending == change.sequence || change.isFresh(at: ProcessInfo.processInfo.systemUptime))
        content
            .offset(x: entering ? change.offset : 0, y: entering ? 4 : 0)
            .opacity(entering ? 0.56 : 1)
            // 新选页要直接到起点，不能把上一轮的尾段动画带进来。
            .animation(nil, value: change.sequence)
            .animation(nil, value: reduceMotion)
            .task(id: TaskKey(sequence: change.sequence, reduceMotion: reduceMotion)) { await present() }
            .onDisappear {
                pending = 0
                presented = change.sequence
            }
    }

    @MainActor
    private func present() async {
        let event = change
        let now = ProcessInfo.processInfo.systemUptime
        guard !Task.isCancelled else { return }
        guard !reduceMotion, event.sequence != presented, event.isFresh(at: now) else {
            pending = 0
            presented = event.sequence
            return
        }

        pending = event.sequence
        let rate = motionRate
        let wait = TabPageStagger.wait(order: order, rate: rate, elapsed: now - event.startedAt)
        do {
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        withAnimation(GlassMotion.tab.speed(rate)) {
            presented = event.sequence
            pending = 0
        }
    }
}
