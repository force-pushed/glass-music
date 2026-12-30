import SwiftUI

/// 避免对整个 TabView 或整个播放页附加动画。每个过渡只改变自己的图层。
enum GlassMotion {
    static let tab = Animation.timingCurve(0.22, 0.8, 0.22, 1, duration: 0.30)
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
        .animation(reduceMotion ? nil : GlassMotion.panel, value: showLyrics)
    }
}

enum GlassSurface: Hashable {
    case nowPlaying, settings, fonts
}

extension View {
    @ViewBuilder
    func glassZoomSource(_ surface: GlassSurface, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            matchedTransitionSource(id: surface, in: namespace)
        } else {
            self
        }
    }

    func glassZoomDestination(_ surface: GlassSurface, in namespace: Namespace.ID) -> some View {
        modifier(GlassZoomDestination(surface: surface, namespace: namespace))
    }
}

private struct GlassZoomDestination: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let surface: GlassSurface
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
