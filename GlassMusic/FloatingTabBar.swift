import SwiftUI

/// 用标签格数表示位置，支持自定义顺序和宽度。预览不改变 TabView 的选中项。
enum TabBarMotion {
    static func position(x: CGFloat, cell: CGFloat, count: Int) -> CGFloat {
        guard cell > 0, count > 0 else { return 0 }
        return min(max(0, x / cell - 0.5), CGFloat(count - 1))
    }

    static func stretch(position: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        let distance = to - from
        guard abs(distance) > 0.001 else { return 0 }
        let fraction = min(1, max(0, (position - from) / distance))
        // 出发、落点和回弹阶段保持原宽，滑行中段略微拉长。
        return 4 * fraction * (1 - fraction) * min(0.34, abs(distance) * 0.18)
    }
}

/// iOS 26 之前的悬浮底栏。用同一条高光跟手移动，松手后只提交一次选择。
struct FloatingTabBar: View {
    let tabs: [RootTab]
    let selection: RootTab
    let labelsVisible: Bool
    let cornerRadius: CGFloat
    let tint: Color
    let onHomeLongPress: () -> Void
    let onSelect: (RootTab) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MotionRate private var motionRate
    @GestureState private var dragX: CGFloat? = nil
    @State private var departure: CGFloat = 0

    var body: some View {
        let surface = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { geo in
            let cell = geo.size.width / CGFloat(max(1, tabs.count))
            let selected = CGFloat(tabs.firstIndex(of: selection) ?? 0)
            let finger = dragX.map { TabBarMotion.position(x: $0, cell: cell, count: tabs.count) }
            let focus = finger ?? selected
            let active = Int(focus.rounded())
            let settle: Animation? = reduceMotion || finger != nil ? nil : GlassMotion.settle.speed(motionRate)

            ZStack {
                TabHighlight(position: reduceMotion ? CGFloat(active) : focus,
                             departure: departure, destination: selected,
                             dragging: finger != nil, cell: cell, tint: tint, reduceMotion: reduceMotion)
                    .allowsHitTesting(false)
                    .animation(settle, value: selection)
                    .animation(settle, value: finger != nil)
                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                        item(tab, active: index == active, proximity: max(0, 1 - abs(focus - CGFloat(index))))
                            .onTapGesture {
                                departure = selected
                                onSelect(tab)
                            }
                            .onLongPressGesture(minimumDuration: 0.45) {
                                guard tab == .discover else { return }
                                GlassHaptics.select()
                                onHomeLongPress()
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(LocalizedStringKey(tab.title)))
                            .accessibilityAddTraits(tab == selection ? [.isSelected, .isButton] : .isButton)
                            .accessibilityAction {
                                departure = selected
                                onSelect(tab)
                            }
                    }
                }
                .animation(settle, value: selection)
                .animation(settle, value: finger != nil)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(drag(cell: cell))
        }
        .transaction { if reduceMotion { $0.animation = nil } }
        .frame(height: 56)
        .padding(4)
        .background { surface.fill(.regularMaterial) }
        .overlay { surface.strokeBorder(.white.opacity(scheme == .dark ? 0.12 : 0.35), lineWidth: 0.7) }
        .clipShape(surface)
        .shadow(color: .black.opacity(scheme == .dark ? 0.26 : 0.12), radius: 12, y: 4)
        .padding(.horizontal, 12)
    }

    private func item(_ tab: RootTab, active: Bool, proximity: CGFloat) -> some View {
        VStack(spacing: 3) {
            GlassIcon(slot: tab.iconSlot, size: 28)
                .scaleEffect(reduceMotion ? 1 : 1 + 0.10 * proximity)
                .offset(y: reduceMotion ? 0 : -2 * proximity)
                .shadow(color: tint.opacity(0.24 * Double(proximity)), radius: 5, y: 2)
            if labelsVisible {
                Text(LocalizedStringKey(tab.title))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
        }
        .opacity(active ? 1 : 0.76)
        .foregroundStyle(active ? tint : Color.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func logicalX(_ x: CGFloat, cell: CGFloat) -> CGFloat {
        layoutDirection == .rightToLeft ? cell * CGFloat(tabs.count) - x : x
    }

    private func drag(cell: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($dragX) { value, x, transaction in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                transaction.animation = nil
                x = logicalX(value.location.x, cell: cell)
            }
            .onEnded { value in
                guard !tabs.isEmpty, abs(value.translation.width) > abs(value.translation.height) else { return }
                let position = TabBarMotion.position(x: logicalX(value.location.x, cell: cell), cell: cell, count: tabs.count)
                departure = position
                onSelect(tabs[Int(position.rounded())])
            }
    }
}

private struct TabHighlight: View, Animatable {
    var position: CGFloat
    let departure: CGFloat
    let destination: CGFloat
    let dragging: Bool
    let cell: CGFloat
    let tint: Color
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let stretch = TabBarMotion.stretch(position: position, from: departure, to: destination)
        let expansion = reduceMotion ? 0 : (dragging ? 0.08 : stretch)
        let shape = Capsule(style: .continuous)
        shape.fill(tint.opacity(0.12))
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.52), tint.opacity(0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 0.8
                )
            }
            .frame(width: max(1, cell - 6) * (1 + expansion), height: 54 - expansion * 12)
            .position(x: (position + 0.5) * cell, y: 28)
    }
}
