import SwiftUI

struct SmartTransitionToggle: View {
    @AppStorage(PlayerManager.smartTransitionKey) private var enabled = false

    var body: some View {
        Toggle(isOn: $enabled) {
            VStack(alignment: .leading, spacing: 4) {
                Text("智能过渡")
                    .font(GlassFont.appFont(14, .semibold))
                    .foregroundStyle(Color.glassLabel)
                Text("智能分析音乐，让歌曲丝滑衔接，让听感更流畅")
                    .font(GlassFont.appFont(12))
                    .foregroundStyle(Color.glassComment)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("smart-transition")
    }
}

enum SettingsChevron {
    case right, down, up, none
}

/// 设置页固定顶栏（放在 safeAreaInset(edge: .top)）：返回键 + 标题 + 搜索框。
/// 磨砂底 + 底部细线，内容从它下面滚过；不再跟着列表滚到状态栏里。
struct SettingsPinnedHeader: View {
    @AppStorage(GlassFont.scaleKey) private var rowFontScale = 1.0
    let title: String
    @Binding var query: String
    let onBack: () -> Void

    var body: some View {
        let _ = rowFontScale
        VStack(spacing: 10) {
            ZStack {
                Text(LocalizedStringKey(title))
                    .font(GlassFont.appFont(19, .bold))
                    .foregroundStyle(Color.glassLabel)
                HStack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.glassLabel)
                            .frame(width: 38, height: 38)
                            .background { GlassPane(shape: Circle()) }
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.92))
                    .accessibilityIdentifier("settings-back")
                    Spacer()
                }
            }
            .frame(height: 40)
            SettingsSearchField(text: $query)
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 10)
        .frame(maxWidth: 860)
        .frame(maxWidth: .infinity)
        .background {
            // 滚动内容在 ultraThinMaterial 下面实时模糊开销大；这里用和页面背景一致的静态渐变（不透明）顶住
            Rectangle()
                .fill(LinearGradient.glassBackdrop)
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.glassComment.opacity(0.14))
                        .frame(height: 0.5)
                }
        }
    }
}

/// 搜索设置输入框（固定在顶栏里：略矮、放大镜用中性灰）
struct SettingsSearchField: View {
    @AppStorage(GlassFont.scaleKey) private var rowFontScale = 1.0
    @Binding var text: String

    var body: some View {
        let _ = rowFontScale
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.glassComment)
            TextField(LocalizedStringKey("搜索设置"), text: $text)
                .accessibilityIdentifier("settings-search")
                .font(GlassFont.appFont(14.5))
                .foregroundStyle(Color.glassLabel)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.glassComment)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background { GlassPane(shape: Capsule()) }
    }
}

/// 设置分组卡片：上方小标题 + 玻璃圆角卡片
struct SettingsGroupCard<Content: View>: View {
    @AppStorage(GlassFont.scaleKey) private var rowFontScale = 1.0
    let title: String
    /// 分组小标题前的图标（SF Symbol，中性灰小点缀）
    var icon: String = ""
    let content: Content

    init(title: String, icon: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        let _ = rowFontScale
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if !icon.isEmpty {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.glassComment)
                }
                Text(LocalizedStringKey(title))
                    .font(GlassFont.appFont(12.5, .semibold))
                    .foregroundStyle(Color.glassComment)
            }
            .padding(.leading, 14)
            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity)
            .background {
                // 设置页滚动时 5 张大卡片各跑一层 Liquid Glass（glassEffect）会掉帧；
                // 这一页背景本身是静态渐变，换成半透明填充（观感接近，几乎零成本）
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.glassGlassFill.opacity(0.58))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .glassCardShadow(radius: 9, y: 3)
        }
    }
}

struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.glassComment.opacity(0.14))
            .frame(height: 0.7)
            .padding(.leading, 60)
            .padding(.trailing, 14)
    }
}

/// 可点击 / 展开的设置行
struct SettingsActionRow: View {
    @AppStorage(GlassFont.scaleKey) private var rowFontScale = 1.0
    let icon: String
    let title: String
    var subtitle: String? = nil
    var trailingText: String? = nil
    var chevron: SettingsChevron = .right
    var action: () -> Void = {}

    var body: some View {
        let _ = rowFontScale
        Button(action: action) {
            HStack(spacing: 14) {
                GlassSettingsIcon(icon: icon)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(GlassFont.appFont(15, .semibold))
                        .foregroundStyle(Color.glassLabel)
                    if let subtitle, !subtitle.isEmpty {
                        Text(LocalizedStringKey(subtitle))
                            .font(GlassFont.appFont(11))
                            .foregroundStyle(Color.glassComment)
                    }
                }
                Spacer(minLength: 8)
                if let trailingText, !trailingText.isEmpty {
                    Text(LocalizedStringKey(trailingText))
                        .font(GlassFont.appFont(11.5, .medium))
                        .foregroundStyle(Color.glassComment)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.glassLabel.opacity(0.06)))
                }
                switch chevron {
                case .right:
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.glassComment.opacity(0.7))
                case .down:
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.glassComment.opacity(0.7))
                case .up:
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.glassComment.opacity(0.7))
                case .none:
                    EmptyView()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.985))
    }
}

/// 带开关的设置行
struct SettingsToggleRow: View {
    @AppStorage(GlassFont.scaleKey) private var rowFontScale = 1.0
    let icon: String
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        let _ = rowFontScale
        HStack(spacing: 14) {
            GlassSettingsIcon(icon: icon)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(GlassFont.appFont(15, .semibold))
                    .foregroundStyle(Color.glassLabel)
                if let subtitle, !subtitle.isEmpty {
                    Text(LocalizedStringKey(subtitle))
                        .font(GlassFont.appFont(11))
                        .foregroundStyle(Color.glassComment)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.glassSwitch)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct MotionRateSettings: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MotionRate.key) private var stored = MotionRate.initial
    @State private var atEnd = false

    private var rate: Double { MotionRate.clamp(stored) }
    private var label: String { String(format: "%.1f×", rate) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("动画速率", systemImage: "speedometer")
                    .font(GlassFont.appFont(15, .semibold))
                Spacer()
                Text(verbatim: label)
                    .monospacedDigit()
                    .foregroundStyle(Color.glassAmber)
                    .accessibilityIdentifier("motion-rate-value")
            }
            HStack {
                Image(systemName: "tortoise").accessibilityHidden(true)
                Slider(value: Binding(get: { rate }, set: { stored = ($0 * 10).rounded() / 10 }),
                       in: MotionRate.range, step: 0.1, onEditingChanged: { editing in
                    if !editing { preview() }
                })
                .accessibilityLabel("动画速率")
                .accessibilityValue(Text(verbatim: label))
                .accessibilityIdentifier("motion-rate")
                Image(systemName: "hare").accessibilityHidden(true)
            }
            HStack(spacing: 14) {
                Button("预览动画", action: preview)
                    .disabled(reduceMotion)
                Capsule()
                    .fill(Color.secondary.opacity(0.12))
                    .frame(height: 8)
                    .overlay {
                        GeometryReader { proxy in
                            Capsule().fill(Color.glassAmber).frame(width: 24, height: 8)
                                .offset(x: atEnd ? max(0, proxy.size.width - 24) : 0)
                        }
                    }
                    .accessibilityHidden(true)
                Button("恢复 1×") {
                    stored = 1
                    preview()
                }
                .accessibilityIdentifier("motion-rate-reset")
            }
            .buttonStyle(.plain)
            .font(GlassFont.appFont(13, .medium))
            Text(LocalizedStringKey(reduceMotion ? "已开启减弱动态效果，部分动画将跳过。" : "调整页面切换、底栏回弹和播放器动效，音乐播放速度不变。"))
                .font(GlassFont.appFont(12))
                .foregroundStyle(Color.glassComment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func preview() {
        guard !reduceMotion else { return }
        withAnimation(GlassMotion.tab.speed(rate)) { atEnd.toggle() }
    }
}
