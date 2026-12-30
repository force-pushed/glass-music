import SwiftUI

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

    mutating func move(from: RootTab, to: RootTab, tabs: [RootTab], rightToLeft: Bool) {
        guard let start = tabs.firstIndex(of: from), let end = tabs.firstIndex(of: to), start != end else { return }
        sequence &+= 1
        let distance = min(46, 28 + CGFloat(abs(end - start) - 1) * 9)
        offset = (end > start) != rightToLeft ? distance : -distance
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

extension View {
    func tabPageEntrance() -> some View {
        modifier(TabPageEntrance())
    }
}

/// 只移动壁纸上方的页面内容，滚动容器与导航栈保留原有身份。
private struct TabPageEntrance: ViewModifier {
    @Environment(\.tabPageChange) private var change
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var motionRate
    @State private var presented = 0

    func body(content: Content) -> some View {
        let entering = !reduceMotion && change.sequence != 0 && change.sequence != presented
        content
            .scaleEffect(entering ? 0.982 : 1, anchor: .top)
            .offset(x: entering ? change.offset : 0, y: entering ? 5 : 0)
            .opacity(entering ? 0.82 : 1)
            .animation(reduceMotion ? nil : GlassMotion.tab.speed(motionRate), value: presented)
            .onAppear { present() }
            .onChange(of: change.sequence) { _ in present() }
    }

    private func present() {
        guard change.sequence != 0, change.sequence != presented else { return }
        presented = change.sequence
    }
}
