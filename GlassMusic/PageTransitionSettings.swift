import SwiftUI

struct PageTransitionSettings: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var rate
    @AppStorage(PageTransitionStyle.key) private var stored = PageTransitionStyle.initial.rawValue
    @State private var previewSequence = 0

    private var selected: PageTransitionStyle { PageTransitionStyle.resolve(stored) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("页面切换动画", systemImage: "rectangle.2.swap")
                    .font(GlassFont.appFont(15, .semibold))
                Spacer()
                Text(LocalizedStringKey(selected.title))
                    .font(GlassFont.appFont(12, .medium))
                    .foregroundStyle(Color.glassAmber)
                    .accessibilityIdentifier("page-transition-current")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 10) {
                ForEach(PageTransitionStyle.allCases) { style in
                    Button {
                        GlassHaptics.select()
                        stored = style.rawValue
                        previewSequence &+= 1
                    } label: {
                        VStack(spacing: 6) {
                            PageMotionPreview(style: style, rate: rate,
                                              sequence: style == selected ? previewSequence : 0,
                                              reduceMotion: reduceMotion)
                                .frame(height: 62)
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(style.title))
                                .font(GlassFont.appFont(11, .medium))
                                .foregroundStyle(style == selected ? Color.glassAmber : Color.glassLabel)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity)
                        .background {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.glassLabel.opacity(style == selected ? 0.09 : 0.035))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(style == selected ? Color.glassAmber : Color.glassComment.opacity(0.14),
                                              lineWidth: style == selected ? 1.5 : 0.6)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("page-transition-\(style.rawValue)")
                    .accessibilityAddTraits(style == selected ? [.isSelected] : [])
                }
            }
            Button("预览页面切换") { previewSequence &+= 1 }
                .disabled(reduceMotion)
                .buttonStyle(.plain)
                .font(GlassFont.appFont(13, .medium))
                .foregroundStyle(Color.glassAmber)
                .accessibilityIdentifier("page-transition-preview")
            Text(LocalizedStringKey(reduceMotion ? "已开启减弱动态效果，页面切换动画将跳过。" : "仅更改底部标签之间的切换效果，不影响音乐播放或播放器内部动效。"))
                .font(GlassFont.appFont(12))
                .foregroundStyle(Color.glassComment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A small, lightweight pair of illustrative pages. Only the tapped/selected
/// tile runs once; the actual rendering uses the same transitions as the app.
private struct PageMotionPreview: View {
    let style: PageTransitionStyle
    let rate: Double
    let sequence: Int
    let reduceMotion: Bool
    @State private var progress: Double = 1
    @State private var showingOld = false
    @State private var staggerProgress = [true, true, true]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.glassLabel.opacity(0.06))
                if style == .stagger {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(0..<3) { index in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(index == 0 ? Color.glassAmber.opacity(0.75) : Color.glassLabel.opacity(0.18))
                                .frame(width: max(8, size.width * (index == 0 ? 0.48 : 0.78)), height: index == 0 ? 5 : 10)
                                .offset(x: staggerProgress[index] ? 0 : size.width * 0.33)
                                .opacity(staggerProgress[index] ? 1 : 0.4)
                        }
                    }
                    .padding(5)
                } else {
                    if showingOld && !style.outgoingOnTop { sample(old: true, size: size) }
                    sample(old: false, size: size)
                    if showingOld && style.outgoingOnTop { sample(old: true, size: size) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.glassLabel.opacity(0.1), lineWidth: 0.5) }
        }
        .animation(nil, value: reduceMotion)
        .task(id: [sequence, reduceMotion ? 1 : 0]) { await runPreview() }
    }

    private func sample(old: Bool, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(old ? Color.blue.opacity(0.55) : Color.glassAmber.opacity(0.75))
                .frame(width: max(8, size.width * (old ? 0.38 : 0.55)), height: 5)
            RoundedRectangle(cornerRadius: 3)
                .fill((old ? Color.blue : Color.glassAmber).opacity(0.18))
                .frame(height: 17)
            HStack(spacing: 3) {
                ForEach(0..<3) { _ in
                    RoundedRectangle(cornerRadius: 2).fill(Color.glassLabel.opacity(0.14)).frame(height: 8)
                }
            }
        }
        .padding(6)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemBackground))
        .modifier(PageMotionLayer(frame: style.frame(progress: progress, direction: 1, outgoing: old),
                                  size: size, direction: 1, source: UnitPoint(x: 0.75, y: 1)))
    }

    @MainActor
    private func runPreview() async {
        guard sequence != 0, !reduceMotion else {
            // A still keyframe makes the nine non-selected tiles visually distinct;
            // only the tapped tile animates, avoiding ten simultaneous animations.
            progress = style == .stagger ? 1 : 0.45
            showingOld = style != .stagger
            staggerProgress = [true, true, true]
            return
        }
        if style == .stagger {
            staggerProgress = [false, false, false]
            do {
                try await Task.sleep(nanoseconds: 16_000_000)
                for i in 0..<3 {
                    guard !Task.isCancelled else { return }
                    withAnimation(GlassMotion.tab.speed(rate)) { staggerProgress[i] = true }
                    try await Task.sleep(nanoseconds: UInt64(TabPageStagger.delay(order: 1, rate: rate) * 1_000_000_000))
                }
            } catch { return }
        } else {
            progress = 0
            showingOld = true
            do {
                try await Task.sleep(nanoseconds: 16_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(style.animation(rate: rate)) { progress = 1 }
                try await Task.sleep(nanoseconds: UInt64((style.duration(rate: rate) + 0.04) * 1_000_000_000))
            } catch { return }
            guard !Task.isCancelled else { return }
            showingOld = false
        }
    }
}

