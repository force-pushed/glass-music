import SwiftUI
import UIKit

/// The selected option affects only root-tab navigation, not player or audio transitions.
enum PageTransitionStyle: String, CaseIterable, Identifiable {
    case stagger, adjacent, cover, retreat, expand, rise, reveal, retract, diffuse, blur

    static let key = "glass.tab.transition.style"
    static let initial = PageTransitionStyle.stagger
    static func resolve(_ raw: String) -> Self { Self(rawValue: raw) ?? initial }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stagger: return "部件依次滑入"
        case .adjacent: return "挨着走"
        case .cover: return "压过来"
        case .retreat: return "退一步"
        case .expand: return "点哪长开"
        case .rise: return "升上来"
        case .reveal: return "揭开"
        case .retract: return "收回去"
        case .diffuse: return "漫开"
        case .blur: return "虚一下"
        }
    }

    var duration: Double {
        switch self {
        case .stagger: return 0.36
        case .adjacent, .cover, .rise: return 0.38
        case .retreat, .reveal, .retract: return 0.42
        case .expand, .diffuse: return 0.48
        case .blur: return 0.34
        }
    }

    func duration(rate: Double) -> Double { duration / MotionRate.clamp(rate) }
    func animation(rate: Double) -> Animation {
        .timingCurve(0.22, 0.75, 0.24, 1, duration: duration(rate: rate))
    }

    var outgoingOnTop: Bool { self == .retract || self == .reveal || self == .diffuse }

    /// In the absence of an old rendering, retract falls back to a short incoming zoom.
    func frame(progress: Double, direction: CGFloat, outgoing: Bool, hasOutgoing: Bool = true) -> PageMotionFrame {
        let p = CGFloat(progress.isFinite ? min(1, max(0, progress)) : 1)
        let d: CGFloat = direction < 0 ? -1 : 1
        let remaining = 1 - p
        var f = PageMotionFrame()
        switch (self, outgoing) {
        case (.adjacent, false): f.x = d * remaining
        case (.adjacent, true): f.x = -d * p
        case (.cover, false): f.x = d * remaining
        case (.cover, true): break
        case (.retreat, false):
            f.x = d * 0.12 * remaining
            f.scale = 1 + 0.10 * remaining
            f.opacity = Double(p)
        case (.retreat, true):
            f.scale = 1 - 0.16 * p
            f.x = -d * 0.08 * p
            f.opacity = Double(1 - 0.7 * p)
        case (.expand, false):
            f.scale = 0.06 + 0.94 * p
            f.opacity = Double(0.12 + 0.88 * p)
            f.anchorAtSource = true
        case (.expand, true): f.opacity = Double(1 - 0.35 * p)
        case (.rise, false): f.y = remaining
        case (.rise, true): break
        case (.reveal, false):
            if !hasOutgoing { f.x = d * 0.10 * remaining; f.opacity = Double(p) }
        case (.reveal, true):
            f.mask = .edgeOutside
            f.reveal = p
        case (.retract, false):
            if !hasOutgoing {
                f.scale = 1 + 0.10 * remaining
                f.opacity = Double(p)
            }
        case (.retract, true):
            f.scale = 1 - 0.94 * p
            f.opacity = Double(1 - p)
            f.anchorAtSource = true
        case (.diffuse, false):
            if !hasOutgoing { f.scale = 0.94 + 0.06 * p; f.opacity = Double(p) }
        case (.diffuse, true):
            f.mask = .radialOutside
            f.reveal = p
            f.opacity = Double(1 - 0.18 * p)
        case (.blur, false):
            f.blur = 10 * remaining
            f.opacity = Double(p)
        case (.blur, true):
            f.blur = 8 * p
            f.opacity = Double(1 - p)
        case (.stagger, false), (.stagger, true): break
        }
        return f
    }

    /// Normalized anchor aligned with the logical destination tab; fallback when native
    /// tab controls fuse their icon hit regions and don't expose individual frames.
    static func source(index: Int, count: Int, rightToLeft: Bool) -> UnitPoint {
        let safeCount = max(1, count)
        let x = (CGFloat(min(max(0, index), safeCount - 1)) + 0.5) / CGFloat(safeCount)
        return UnitPoint(x: rightToLeft ? 1 - x : x, y: 1)
    }
}

enum PageMotionMaskKind: Equatable { case none, edgeOutside, radialOutside }

struct PageMotionFrame: Equatable {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var opacity: Double = 1
    var blur: CGFloat = 0
    var mask: PageMotionMaskKind = .none
    var reveal: CGFloat = 1
    var anchorAtSource = false
}

/// Same geometry used in the selected page and the miniature settings preview.
struct PageMotionMask: Shape {
    var kind: PageMotionMaskKind
    var reveal: CGFloat
    var direction: CGFloat
    var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let p = min(max(0, reveal), 1)
        switch kind {
        case .none: return Path(rect)
        case .edgeOutside:
            let width = rect.width * p
            let x = direction < 0 ? rect.maxX - width : rect.minX
            var path = Path(rect)
            path.addRect(CGRect(x: x, y: rect.minY, width: width, height: rect.height))
            return path
        case .radialOutside:
            let radius = hypot(rect.width / 2, rect.height / 2) * p
            var path = Path(rect)
            path.addEllipse(in: CGRect(x: rect.midX - radius, y: rect.midY - radius,
                                       width: 2 * radius, height: 2 * radius))
            return path
        }
    }
}

struct PageMotionLayer: ViewModifier {
    let frame: PageMotionFrame
    let size: CGSize
    let direction: CGFloat
    let source: UnitPoint
    func body(content: Content) -> some View {
        content
            .mask(PageMotionMask(kind: frame.mask, reveal: frame.reveal, direction: direction)
                .fill(style: FillStyle(eoFill: true)))
            .modifier(PageMotionTransform(frame: frame, size: size, source: source))
    }
}

/// Live content is never masked or clipped, not even by an identity rectangle:
/// the scroll view needs to render into the native status/tab bar safe areas.
private struct PageMotionTransform: ViewModifier {
    let frame: PageMotionFrame
    let size: CGSize
    let source: UnitPoint
    func body(content: Content) -> some View {
        content
            .scaleEffect(frame.scale, anchor: frame.anchorAtSource ? source : .center)
            .offset(x: frame.x * size.width, y: frame.y * size.height)
            .opacity(frame.opacity)
            .blur(radius: frame.blur)
    }
}

struct TabPageMotion {
    let change: TabPageChange
    let style: PageTransitionStyle
    let speed: Double
    let source: UnitPoint
    let outgoing: UIImage?
}

private struct TabPageMotionKey: EnvironmentKey { static let defaultValue: TabPageMotion? = nil }

extension EnvironmentValues {
    var tabPageMotion: TabPageMotion? {
        get { self[TabPageMotionKey.self] }
        set { self[TabPageMotionKey.self] = newValue }
    }
}

extension View {
    /// Applied to each actual foreground root, never the wallpaper or bottom bar.
    func tabForegroundTransition() -> some View { modifier(TabForegroundTransition()) }
}

private struct TabForegroundTransition: ViewModifier {
    @Environment(\.tabPageMotion) private var event
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presentedSequence = 0
    @State private var finishedSequence = 0
    @State private var pendingSequence = 0
    @State private var viewportSize = CGSize.zero

    private struct TaskKey: Equatable {
        let sequence: Int
        let reduceMotion: Bool
    }

    func body(content: Content) -> some View {
        let sequence = event?.change.sequence ?? 0
        let active = !reduceMotion && sequence != 0 && finishedSequence != sequence &&
            (pendingSequence == sequence || (event?.change.isFresh(at: ProcessInfo.processInfo.systemUptime) ?? false))
        let motion = active ? event : nil
        let progress: Double = presentedSequence == sequence ? 1 : 0
        let direction = motion?.change.offset ?? 1
        let style = motion?.style ?? .stagger
        let source = motion?.source ?? .bottom
        // Keep the original ScrollView (or Search's stack) as the layout root.
        // GeometryReader in a background observes its proposal without taking it
        // over; only transient snapshot layers may have a clipping boundary.
        content
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { viewportSize = proxy.size }
                        .onChange(of: proxy.size) { viewportSize = $0 }
                }
            }
            .modifier(PageMotionTransform(frame: style.frame(progress: motion == nil ? 1 : progress,
                                                              direction: direction, outgoing: false,
                                                              hasOutgoing: motion?.outgoing != nil),
                                          size: viewportSize, source: source))
            .allowsHitTesting(motion == nil || progress == 1)
            .accessibilityHidden(motion != nil && progress == 0)
            .background {
                if let image = motion?.outgoing, !style.outgoingOnTop {
                    snapshotLayer(image: image, style: style, progress: progress,
                                  direction: direction, source: source)
                }
            }
            .overlay {
                if let image = motion?.outgoing, style.outgoingOnTop {
                    snapshotLayer(image: image, style: style, progress: progress,
                                  direction: direction, source: source)
                }
            }
        .animation(nil, value: sequence)
        .animation(nil, value: reduceMotion)
        .task(id: TaskKey(sequence: sequence, reduceMotion: reduceMotion)) { await present() }
        .onDisappear {
            pendingSequence = 0
            finishedSequence = sequence
            presentedSequence = sequence
        }
    }

    private func snapshotLayer(image: UIImage, style: PageTransitionStyle, progress: Double,
                               direction: CGFloat, source: UnitPoint) -> some View {
        GeometryReader { proxy in
            oldLayer(image: image, style: style, progress: progress,
                     size: proxy.size, direction: direction, source: source)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func oldLayer(image: UIImage, style: PageTransitionStyle, progress: Double,
                          size: CGSize, direction: CGFloat, source: UnitPoint) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
            .modifier(PageMotionLayer(frame: style.frame(progress: progress, direction: direction, outgoing: true),
                                      size: size, direction: direction, source: source))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @MainActor
    private func present() async {
        guard let event else {
            pendingSequence = 0
            return
        }
        let sequence = event.change.sequence
        guard !Task.isCancelled, !reduceMotion, sequence != finishedSequence,
              event.change.isFresh(at: ProcessInfo.processInfo.systemUptime) else {
            pendingSequence = 0
            finishedSequence = sequence
            presentedSequence = sequence
            return
        }
        pendingSequence = sequence
        do {
            try await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(event.style.animation(rate: event.speed)) { presentedSequence = sequence }
            try await Task.sleep(nanoseconds: UInt64((event.style.duration(rate: event.speed) + 0.04) * 1_000_000_000))
        } catch { return }
        guard !Task.isCancelled else { return }
        pendingSequence = 0
        finishedSequence = sequence
    }
}
