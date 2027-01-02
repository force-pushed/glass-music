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


enum SettingsCategory: String, CaseIterable, Identifiable {
    case appearance, motion, sound, account, data, about

    var id: String { rawValue }
    var title: String {
        switch self {
        case .appearance: return "外观与界面"
        case .motion: return "动画与转场"
        case .sound: return "播放与音效"
        case .account: return "账号与平台"
        case .data: return "数据管理"
        case .about: return "关于与支持"
        }
    }
    var subtitle: String {
        switch self {
        case .appearance: return "主题、壁纸、字体与导航"
        case .motion: return "动画速率与页面切换"
        case .sound: return "音源、音质、播放与均衡器"
        case .account: return "登录与平台显示"
        case .data: return "备份与恢复"
        case .about: return "版本、更新、诊断与帮助"
        }
    }
    var icon: String {
        switch self {
        case .appearance: return "paintpalette.fill"
        case .motion: return "square.on.square"
        case .sound: return "waveform"
        case .account: return "person.crop.circle.badge.checkmark"
        case .data: return "externaldrive.fill"
        case .about: return "info.circle.fill"
        }
    }
}

/// 分类仅是导航；原设置控件在分类页和全局搜索中使用同一实现。
struct SettingsCategoryDashboard: View {
    let version: String
    let onSelect: (SettingsCategory) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(GlassFont.scaleKey) private var textScale = 1.0

    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize || textScale > 1.2 {
            return [GridItem(.flexible(), spacing: 10)]
        }
        return [GridItem(.adaptive(minimum: 148), spacing: 12)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("个性化你的音乐体验")
                        .font(GlassFont.appFont(21, .bold))
                        .foregroundStyle(Color.glassLabel)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("选择分类，或搜索任意设置")
                        .font(GlassFont.appFont(12))
                        .foregroundStyle(Color.glassComment)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Text(verbatim: "v" + version)
                    .font(GlassFont.appFont(11, .medium))
                    .foregroundStyle(Color.glassComment)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.glassLabel.opacity(0.06)))
            }
            .padding(.horizontal, 4)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(SettingsCategory.allCases) { category in
                    Button {
                        onSelect(category)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                GlassSettingsIcon(icon: category.icon, size: 30)
                                    .frame(width: 36, height: 36)
                                    .accessibilityHidden(true)
                                Spacer(minLength: 6)
                                Image(systemName: "chevron.forward")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.glassComment)
                                    .accessibilityHidden(true)
                            }
                            Text(LocalizedStringKey(category.title))
                                .font(GlassFont.appFont(15, .semibold))
                                .foregroundStyle(Color.glassLabel)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(LocalizedStringKey(category.subtitle))
                                .font(GlassFont.appFont(11.5))
                                .foregroundStyle(Color.glassComment)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.glassGlassFill.opacity(0.68))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(Color.glassLabel.opacity(0.07), lineWidth: 0.75)
                                }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.985))
                    .accessibilityLabel(Text(LocalizedStringKey(category.title)))
                    .accessibilityHint(Text(LocalizedStringKey(category.subtitle)))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("settings-category-" + category.rawValue)
                }
            }
        }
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
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.glassLabel)
                        .frame(width: 44, height: 44)
                        .background { GlassPane(shape: Circle()) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.92))
                .accessibilityLabel("返回")
                .accessibilityIdentifier("settings-back")
                Text(LocalizedStringKey(title))
                    .font(GlassFont.appFont(25, .bold))
                    .foregroundStyle(Color.glassLabel)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            SettingsSearchField(text: $query)
        }
        .padding(.horizontal, 20)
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
        .frame(minHeight: 46)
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
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if !icon.isEmpty {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.glassComment)
                }
                Text(LocalizedStringKey(title))
                    .font(GlassFont.appFont(16, .semibold))
                    .foregroundStyle(Color.glassLabel)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, 8)
            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity)
            .background {
                // 设置页滚动时 5 张大卡片各跑一层 Liquid Glass（glassEffect）会掉帧；
                // 这一页背景本身是静态渐变，换成半透明填充（观感接近，几乎零成本）
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.glassGlassFill.opacity(0.58))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
            HStack(spacing: 12) {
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
            .padding(.vertical, 11)
            .frame(minHeight: 48)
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
    @AppStorage(MotionRate.key) private var stored = MotionRate.initial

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
                       in: MotionRate.range, step: 0.1)
                .accessibilityLabel("动画速率")
                .accessibilityValue(Text(verbatim: label))
                .accessibilityIdentifier("motion-rate")
                Image(systemName: "hare").accessibilityHidden(true)
            }
        }
    }
}
