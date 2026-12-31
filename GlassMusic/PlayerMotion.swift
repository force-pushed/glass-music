import SwiftUI

/// 只在手指离开时决定是否切歌。拖动距离有阻尼，速度预测不允许反向换歌。
enum TrackSwipe {
    enum Direction: Equatable { case next, previous }

    static func startsHorizontally(at x: CGFloat, width: CGFloat, translation: CGSize) -> Bool {
        x >= 48 && x <= width - 48 && abs(translation.width) > abs(translation.height) * 1.25
    }

    static func direction(translation: CGSize, projectedX: CGFloat, width: CGFloat) -> Direction? {
        let x = translation.width
        let distance = min(80, max(52, width * 0.18))
        let flick = abs(x) >= 24 && x * projectedX > 0 && abs(projectedX) >= distance * 2
        guard abs(x) > abs(translation.height) * 1.25, abs(x) >= distance || flick else { return nil }
        return x < 0 ? .next : .previous
    }

    static func offset(for x: CGFloat, width: CGFloat) -> CGFloat {
        let limit = max(1, width * 0.32)
        return x / (1 + abs(x) / limit)
    }
}

/// 只对中间内容做换曲过渡。手势取消时 GestureState 自动复位，播放动作不依赖动画完成。
struct PlayerTrackSwipe: ViewModifier {
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var motionRate
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("glass.swipeSwitchSong") private var swipeEnabled = true
    let enabled: Bool
    var onDragChanged: ((Bool) -> Void)?

    private struct Drag {
        let origin: String?
        let horizontal: Bool
        var x: CGFloat = 0
    }

    @GestureState private var drag: Drag? = nil
    @State private var arrival: (id: String, x: CGFloat)?

    private var trackID: String? { player.currentSong?.identityKey }
    private var canDrag: Bool { enabled && swipeEnabled && scenePhase == .active && trackID != nil }

    func body(content: Content) -> some View {
        let width = UIScreen.main.bounds.width
        let dragging = canDrag && drag?.horizontal == true && drag?.origin == trackID
        let x = dragging && !reduceMotion ? TrackSwipe.offset(for: drag?.x ?? 0, width: width) : 0
        let progress = abs(x) / max(1, width * 0.32)
        let incoming = arrival?.id == trackID ? (arrival?.x ?? 0) : 0
        let transition = AnyTransition.asymmetric(
            insertion: .opacity.combined(with: .offset(x: incoming)).combined(with: .scale(scale: 0.96)),
            removal: .opacity.combined(with: .offset(x: x * 0.6)).combined(with: .scale(scale: 0.93))
        )
        ZStack {
            content
                .scaleEffect(1 - progress * 0.055)
                .opacity(1 - Double(progress) * 0.24)
                .offset(x: x)
                // 跟手时不插值，仅在松手或取消后按设置速率回弹。
                .animation(dragging || reduceMotion ? nil : GlassMotion.settle.speed(motionRate), value: dragging)
                .id(trackID)
                .transition(enabled && !reduceMotion ? transition : .identity)
        }
        .animation(enabled && !reduceMotion ? GlassMotion.track.speed(motionRate) : nil, value: trackID)
        .highPriorityGesture(swipe(width: width), including: canDrag ? .all : .subviews)
        .onChange(of: dragging) { onDragChanged?($0) }
        .onChange(of: trackID) { id in
            if arrival?.id != id { arrival = nil }
        }
    }

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .updating($drag) { value, state, transaction in
                transaction.animation = nil
                if state == nil {
                    state = Drag(origin: trackID, horizontal: TrackSwipe.startsHorizontally(
                        at: value.startLocation.x, width: width, translation: value.translation
                    ))
                }
                state?.x = value.translation.width
            }
            .onEnded { value in
                guard canDrag, let drag, drag.horizontal, drag.origin == trackID,
                      let direction = TrackSwipe.direction(translation: value.translation,
                                                            projectedX: value.predictedEndTranslation.width,
                                                            width: width) else { return }
                GlassHaptics.tap()
                switch direction {
                case .next: player.next()
                case .previous: player.previous()
                }
                guard let id = trackID, id != drag.origin else { return }
                arrival = (id, width * (direction == .next ? 0.22 : -0.22))
            }
    }
}

// MARK: - 封面与歌词共用一张封面

private struct ArtworkBounds: PreferenceKey {
    static var defaultValue: [Bool: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [Bool: Anchor<CGRect>], nextValue: () -> [Bool: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func artworkSlot(lyrics: Bool) -> some View {
        anchorPreference(key: ArtworkBounds.self, value: .bounds) { [lyrics: $0] }
    }
}

/// 两个页面只给出实际布局后的封面位置。始终以大图尺寸加载，缩放过程中不切换缓存尺寸。
struct PlayerArtwork<Artwork: View>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var motionRate
    let showLyrics: Bool
    let size: CGFloat
    @ViewBuilder var artwork: () -> Artwork

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(ArtworkBounds.self) { anchors in
            GeometryReader { proxy in
                if let anchor = anchors[showLyrics], size > 0 {
                    let rect = proxy[anchor]
                    artwork()
                        .scaleEffect(rect.width / size)
                        .position(x: rect.midX, y: rect.midY)
                        .animation(reduceMotion ? nil : GlassMotion.panel.speed(motionRate), value: showLyrics)
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}
