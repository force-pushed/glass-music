import SwiftUI
import UIKit

enum RootTab: String, CaseIterable, Identifiable {
    case discover
    case search
    case library
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: return "主页"
        case .search: return "搜索"
        case .library: return "音乐库"
        case .profile: return "我的"
        }
    }

    var icon: String {
        switch self {
        case .discover: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        case .profile: return "person.crop.circle"
        }
    }
}
struct RootView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared
    @AppStorage("glass.themeMode") private var themeModeRaw = GlassThemeMode.system.rawValue
    @StateObject private var tabOrderStore = TabOrderStore.shared

    @State private var selection: RootTab = .discover
    @State private var showPlayer = false
    @Namespace private var nowPlayingTransition
    @AppStorage("glass.disclaimerAccepted") private var disclaimerAccepted = false
    /// 底栏是否显示文字（关闭后只显示图标）
    @AppStorage("glass.tabLabelsVisible") private var tabLabelsVisible = true
    @AppStorage("glass.homeSource") private var homeSourceRaw = SearchProvider.netease.rawValue
    @AppStorage("glass.legacyTabCornerRadius") private var legacyTabCornerRadius = 32.0
    @AppStorage("glass.legacyTabWidth") private var legacyTabWidth = 356.0
    @AppStorage("glass.legacyTabOffsetX") private var legacyTabOffsetX = 0.0
    @AppStorage("glass.legacyTabOffsetY") private var legacyTabOffsetY = 0.0
    @AppStorage("glass.uiStyle") private var uiStyleRaw = GlassUIStyle.liquid.rawValue
    @AppStorage("glass.iconStyle") private var iconStyleRaw = AppIconStyle.ktClay.rawValue
    @State private var showHomePlatformMenu = false
    private var themeMode: GlassThemeMode {
        GlassThemeMode(rawValue: themeModeRaw) ?? .system
    }

    private var usesSystemFloatingTabBar: Bool {
        if #available(iOS 26, *) { return true }
        return false
    }

    private var legacyTabResolvedWidth: CGFloat {
        min(CGFloat(legacyTabWidth), max(300, UIScreen.main.bounds.width - 28))
    }

    private var isNativeClean: Bool {
        GlassUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    /// 用户自定义的底部标签栏顺序
    private var orderedTabs: [RootTab] {
        tabOrderStore.titles.compactMap { title in
            RootTab.allCases.first { $0.title == title }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: RootTab) -> some View {
        switch tab {
        case .discover: DiscoverView()
        case .search: SearchView()
        case .library: LibraryView()
        case .profile: ProfileView()
        }
    }

    var body: some View {
        let _ = theme.accent
        let tabs = orderedTabs
        let selectedIndex = tabs.firstIndex(of: selection) ?? 0
        let rootTabs = TabView(selection: $selection) {
            ForEach(tabs) { tab in
                TabSwitchAnimator(index: tabs.firstIndex(of: tab) ?? 0, selectedIndex: selectedIndex) {
                    tabContent(tab)
                }
                    .tabItem {
                        if let asset = (AppIconStyle(rawValue: iconStyleRaw) ?? .ktClay).tabAsset(for: tab.iconSlot) {
                            Label {
                                Text(tabLabelsVisible ? tab.title : "")
                            } icon: {
                                Image(asset)
                            }
                        } else {
                            Label(tabLabelsVisible ? tab.title : "", systemImage: tab.icon)
                        }
                    }
                    .tag(tab)
            }
        }
        .tint(Color.glassAmber)
        .background {
            TabBarAppearanceConfigurator(
                hidesSystemTabBarOnLegacy: !usesSystemFloatingTabBar,
                onHomeLongPress: { showHomePlatformMenu = true }
            )
        }

        ZStack {
            // iOS 26 用系统 tab accessory，把迷你播放器缩进底栏槽位；旧系统走自绘胶囊底栏。
            if #available(iOS 26.0, *) {
                rootTabs
                    // iOS 26：向下滚动时系统 Tab 栏收成胶囊，内容获得更多空间
                    .tabBarMinimizeBehavior(.onScrollDown)
                    .modifier(
                        MiniPlayerAccessoryModifier(
                            isActive: player.currentSong != nil,
                            showPlayer: $showPlayer,
                            clock: player.clock,
                            colorScheme: colorScheme,
                            transitionNamespace: nowPlayingTransition
                        )
                    )
            } else {
                rootTabs
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        legacyFloatingTabBar
                    }
            }
        }
        .preferredColorScheme(themeMode.colorScheme)
        .confirmationDialog("主页平台", isPresented: $showHomePlatformMenu, titleVisibility: .visible) {
            platformSelectionMenu
        }
        .fullScreenCover(isPresented: $showPlayer) {
            GlassNowPlayingPresentation(isPresented: $showPlayer, namespace: nowPlayingTransition)
        }
        .overlay(alignment: .topTrailing) {
            DebugFPSOverlay()
                .padding(.top, 60)
                .padding(.trailing, 12)
        }
        .onAppear {
            // 启动已完成：标记本次启动正常（供下次启动检测闪退）
            CrashReporter.shared.markLaunchCompleted()
            // 启动后自动检查更新，发现新版本弹窗提示（演示 / UI 测试模式不弹）
            UpdatePromptCenter.shared.scheduleLaunchCheck()
        }
        .onChange(of: scenePhase) { phase in
            // 回到前台：有挂起的更新弹窗就补弹，否则静默查一次；进后台停掉前台轮询
            if phase == .active {
                UpdatePromptCenter.shared.handleBecomeActive()
            } else if phase == .background {
                UpdatePromptCenter.shared.handleEnterBackground()
            }
        }
        .glassUpdatePrompt()
        // 下载进度横幅（歌曲下载 / 更新包下载）挂在顶部，所有页面可见
        .overlay(alignment: .top) {
            if showPlayer {
                EmptyView()
            } else {
                DownloadProgressBanner()
                    .padding(.top, 58)
            }
        }
    }

    private var legacyFloatingTabBar: some View {
        VStack(spacing: 8) {
            if player.currentSong != nil {
                MiniPlayerView(
                    showPlayer: $showPlayer,
                    presentation: .dock,
                    transitionNamespace: nowPlayingTransition
                )
                    .environmentObject(player.clock)
                    .padding(.horizontal, 12)
                    .transition(reduceMotion ? .identity : .offset(y: 16).combined(with: .opacity))
            }

            KumoneGlassTabBar(
                items: orderedTabs.map {
                    KumoneGlassTabBar.Item(tab: $0, title: $0.title, icon: $0.icon, slot: $0.iconSlot)
                },
                selection: selection,
                labelsVisible: tabLabelsVisible,
                accentIsNativeClean: isNativeClean,
                onHomeLongPress: { showHomePlatformMenu = true }
            ) { tab in
                guard selection != tab else { return }
                GlassHaptics.select()
                selection = tab
            }
            .frame(width: legacyTabResolvedWidth)
        }
        .animation(reduceMotion ? nil : GlassMotion.settle, value: player.currentSong != nil)
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
        .offset(x: CGFloat(legacyTabOffsetX), y: CGFloat(legacyTabOffsetY))
    }

    @ViewBuilder
    private var platformSelectionMenu: some View {
        let current = SearchProvider(rawValue: homeSourceRaw) ?? platformPrefs.enabledSearchProviders.first ?? .netease
        Text("主页平台")
        ForEach(platformPrefs.enabledSearchProviders) { provider in
            Button {
                GlassHaptics.select()
                homeSourceRaw = provider.rawValue
            } label: {
                Label(LocalizedStringKey(provider.rawValue), systemImage: provider == current ? "checkmark" : provider.icon)
            }
        }
    }
}

/// 全屏封面继承根视图的环境对象，只需额外传入独立更新的播放时钟。
struct GlassNowPlayingPresentation: View {
    @EnvironmentObject private var player: PlayerManager
    @Binding var isPresented: Bool
    let namespace: Namespace.ID

    var body: some View {
        PlayerView(isPresented: $isPresented)
            .environmentObject(player.clock)
            .modifier(PlayerPullDown(isPresented: $isPresented))
            .glassZoomDestination(.nowPlaying, in: namespace)
    }
}

/// 系统缩放已带交互收起手势。仅在普通全屏模式下补上顶部下拉，保留标题点按。
private struct PlayerPullDown: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var appleLayout = AppleMusicLayoutStore.shared
    @Binding var isPresented: Bool
    @GestureState(resetTransaction: Transaction(animation: GlassMotion.settle)) private var drag: CGFloat = 0
    @State private var closingOffset: CGFloat = 0

    @ViewBuilder
    func body(content: Content) -> some View {
        if GlassMotion.usesZoom(reduceMotion: reduceMotion) {
            content
        } else {
            GeometryReader { proxy in
                let entry = appleLayout.entry(for: .top)
                let bounds = proxy.frame(in: .global)
                let hitArea = CGRect(x: bounds.midX + entry.x - 90 * entry.scale,
                                     y: bounds.minY + entry.y,
                                     width: 180 * entry.scale, height: 82 * entry.scale)
                content
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .offset(y: reduceMotion ? 0 : max(drag, closingOffset))
                    .simultaneousGesture(dismissGesture(in: hitArea))
            }
        }
    }

    private func dismissGesture(in hitArea: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { value, offset, _ in
                guard hitArea.contains(value.startLocation), !reduceMotion,
                      value.translation.height > abs(value.translation.width) else {
                    offset = 0
                    return
                }
                offset = max(0, value.translation.height)
            }
            .onEnded { value in
                let dy = value.translation.height
                guard hitArea.contains(value.startLocation), dy > abs(value.translation.width),
                      dy > 110 || (dy > 24 && value.predictedEndTranslation.height > 190) else { return }
                GlassHaptics.medium()
                closingOffset = dy
                isPresented = false
            }
    }
}

struct PlatformPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let current: SearchProvider
    let providers: [SearchProvider]
    let onSelect: (SearchProvider) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("选择主页平台")
                .font(GlassFont.appFont(19, .bold))
                .foregroundStyle(Color.glassLabel)
            ForEach(providers) { provider in
                Button {
                    onSelect(provider)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: provider == current ? "checkmark.circle.fill" : provider.icon)
                            .foregroundStyle(provider == current ? Color.glassAmber : Color.glassComment)
                        Text(LocalizedStringKey(provider.rawValue))
                            .font(GlassFont.appFont(15, .medium))
                            .foregroundStyle(Color.glassLabel)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background { GlassPane(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .background(Color.clear)
        .modifier(PlatformPickerPresentation(providersCount: providers.count))
    }
}

private struct ClearSheetBackground: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.clear)
        } else {
            content
        }
    }
}

/// 以靠近上一个标签的一侧为轴收至原尺寸。始终覆盖屏幕，避免浅色背景闪现。
private struct TabSwitchAnimator<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    let selectedIndex: Int
    @ViewBuilder var content: () -> Content
    @State private var appeared = false

    var body: some View {
        let selected = index == selectedIndex
        content()
            .scaleEffect(reduceMotion || (selected && appeared) ? 1 : 1.036,
                         anchor: index > selectedIndex ? .leading : .trailing)
            .animation(selected && !reduceMotion ? GlassMotion.tab : nil, value: selected)
            .onAppear {
                guard !appeared else { return }
                withAnimation(reduceMotion ? nil : GlassMotion.tab) { appeared = true }
            }
    }
}

@available(iOS 26.0, *)
private struct MiniPlayerAccessoryModifier: ViewModifier {
    let isActive: Bool
    @Binding var showPlayer: Bool
    let clock: PlaybackClock
    let colorScheme: ColorScheme
    let transitionNamespace: Namespace.ID

    private var accessory: some View {
        MiniPlayerView(
            showPlayer: $showPlayer,
            presentation: .accessory,
            transitionNamespace: transitionNamespace
        )
            .padding(.horizontal, 12)
            .environmentObject(clock)
            .environment(\.colorScheme, colorScheme)
    }

    func body(content: Content) -> some View {
        // 始终附加 accessory（避免 TabView 子树因分支切换被重建）。
        // 没歌时：iOS 26.1+ 用 isEnabled: false 关掉槽位（否则会画一个空玻璃胶囊占位）；
        // 26.0 没有这个参数，只能退回旧写法（空内容）。
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isActive) { accessory }
        } else {
            content.tabViewBottomAccessory {
                if isActive { accessory }
            }
        }
    }
}

private struct KumoneGlassTabBar: View {
    struct Item: Identifiable {
        let tab: RootTab
        let title: String
        let icon: String
        var slot: GlassIconSlot
        var id: RootTab { tab }
    }

    let items: [Item]
    let selection: RootTab
    var labelsVisible: Bool
    var accentIsNativeClean: Bool
    var onHomeLongPress: (() -> Void)?
    var onSelect: (RootTab) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var dragX: CGFloat?
    @State private var isDragging = false

    private let innerInset: CGFloat = 4
    private let contentHeight: CGFloat = 56
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let count = max(items.count, 1)
            let cellW = geo.size.width / CGFloat(count)
            let selectedIndex = items.firstIndex(where: { $0.tab == selection }) ?? 0
            let restX = cellW * (CGFloat(selectedIndex) + 0.5)
            let pillX = isDragging
                ? min(max(dragX ?? restX, cellW / 2), geo.size.width - cellW / 2)
                : restX

            ZStack(alignment: .leading) {
                selectionPill
                    .frame(width: cellW - 8, height: contentHeight)
                    .position(x: pillX, y: geo.size.height / 2)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        itemLabel(item)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(cellW: cellW, count: count))
        }
        .frame(height: contentHeight)
        .padding(innerInset)
        .background { Capsule().fill(.regularMaterial) }
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(colorScheme == .dark ? 0.08 : 0.20), lineWidth: 0.5)
        }
        .clipShape(Capsule())
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.12), radius: 12, y: 4)
        .padding(.horizontal, 12)
    }

    private func itemLabel(_ item: Item) -> some View {
        let isSelected = selection == item.tab
        return VStack(spacing: 3) {
            // 可切换的图标风格（系统符号 / 各套贴纸图标），选中时略放大 + 柔光
            GlassIcon(slot: item.slot, size: isSelected ? 30 : 28)
                .opacity(isSelected ? 1 : 0.78)
                .saturation(isSelected ? 1 : 0.9)
                .shadow(color: isSelected ? Color.glassAmber.opacity(0.35) : .clear, radius: 6, y: 2)
            if labelsVisible {
                Text(item.title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(isSelected
                         ? AnyShapeStyle(accentIsNativeClean ? Color.red : Color.glassAmber)
                         : AnyShapeStyle(Color.primary.opacity(0.8)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            guard item.tab == .discover else { return }
            GlassHaptics.select()
            onHomeLongPress?()
        })
    }

    private var selectionPill: some View {
        Capsule(style: .continuous)
            .fill(colorScheme == .dark
                  ? Color.white.opacity(0.10)
                  : Color.black.opacity(0.075))
    }

    private func index(for x: CGFloat, cellW: CGFloat, count: Int) -> Int {
        min(max(Int(x / cellW), 0), count - 1)
    }

    private func dragGesture(cellW: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging && abs(value.translation.width) < 8 { return }
                isDragging = true
                dragX = value.location.x
                let tab = items[index(for: value.location.x, cellW: cellW, count: count)].tab
                if tab != selection { onSelect(tab) }
            }
            .onEnded { value in
                let tab = items[index(for: value.location.x, cellW: cellW, count: count)].tab
                withAnimation(reduceMotion ? nil : GlassMotion.settle) {
                    onSelect(tab)
                    dragX = nil
                    isDragging = false
                }
            }
    }
}

private struct PlatformPickerPresentation: ViewModifier {
    let providersCount: Int

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content
                .modifier(ClearSheetBackground())
                .presentationDetents([.height(CGFloat(116 + providersCount * 60))])
                .presentationDragIndicator(.visible)
        } else {
            content
        }
    }
}

private struct VisualEffectBlur: UIViewRepresentable {
    var style: UIBlurEffect.Style

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: style))
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: style)
    }
}

// MARK: - 系统 TabBar 清透风格（实例级配置）
// 系统 TabView 创建之后，`UITabBar.appearance()` 全局代理对已存在的实例不再生效，
// 所以每个 tab 页面内放一个 TabBarAppearanceConfigurator，通过 tabBarController
// 拿到当前 UITabBar 实例，直接设置固定清透外观（全透明、无阴影）。

struct TabBarAppearanceConfigurator: UIViewControllerRepresentable {
    var hidesSystemTabBarOnLegacy = true
    var onHomeLongPress: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onHomeLongPress: onHomeLongPress)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        // 纯外观配置视图：禁止拦截触摸，避免透明全屏视图吃掉页面按钮点击
        controller.view.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            Self.apply(
                from: controller,
                hidesSystemTabBarOnLegacy: hidesSystemTabBarOnLegacy,
                coordinator: context.coordinator
            )
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.onHomeLongPress = onHomeLongPress
        DispatchQueue.main.async {
            Self.apply(
                from: uiViewController,
                hidesSystemTabBarOnLegacy: hidesSystemTabBarOnLegacy,
                coordinator: context.coordinator
            )
        }
    }

    /// 固定清透风格：全透明背景、无阴影；选中态用主题色，
    /// 材质与模糊完全交给系统对底层页面内容的渲染，不再支持手动调节透明度
    private static func apply(
        from controller: UIViewController,
        hidesSystemTabBarOnLegacy: Bool,
        coordinator: Coordinator
    ) {
        guard let tabBar = controller.tabBarController?.tabBar else { return }
        installHomeLongPress(on: tabBar, coordinator: coordinator)
        if #available(iOS 26, *) {
            tabBar.isHidden = false
        } else if hidesSystemTabBarOnLegacy {
            tabBar.isHidden = true
            tabBar.isTranslucent = true
            return
        } else {
            tabBar.isHidden = false
        }
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        // 超薄材质模糊：与迷你播放器一致的清透玻璃透明度
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = UIColor.glassAmber
        tabBar.isTranslucent = true
    }

    private static func installHomeLongPress(on tabBar: UITabBar, coordinator: Coordinator) {
        let controls = tabBar.subviews
            .flatMap { descendants(of: $0) }
            .compactMap { $0 as? UIControl }
            .filter { !$0.isHidden && $0.alpha > 0 && $0.bounds.width > 0 }
            .sorted { $0.frame.minX < $1.frame.minX }
        // 移除旧的（标签栏顺序变化后旧的“主页”可能已不是最左）
        for control in controls {
            control.gestureRecognizers?
                .filter { $0.name == Coordinator.gestureName }
                .forEach { control.removeGestureRecognizer($0) }
        }
        // 动态排序后按标题找“主页”，找不到再退回最左按钮
        let homeButton = controls.first(where: { containsLabel($0, text: "主页") || containsLabel($0, text: "Home") }) ?? controls.first
        guard let homeButton else { return }

        let gesture = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleHomeLongPress(_:)))
        gesture.name = Coordinator.gestureName
        gesture.minimumPressDuration = 0.45
        gesture.cancelsTouchesInView = true
        homeButton.addGestureRecognizer(gesture)
    }

    private static func containsLabel(_ view: UIView, text: String) -> Bool {
        if let label = view as? UILabel, label.text == text { return true }
        if view.accessibilityLabel == text { return true }
        return view.subviews.contains { containsLabel($0, text: text) }
    }

    private static func descendants(of view: UIView) -> [UIView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    final class Coordinator: NSObject {
        static let gestureName = "glass.homePlatformLongPress"
        var onHomeLongPress: (() -> Void)?

        init(onHomeLongPress: (() -> Void)?) {
            self.onHomeLongPress = onHomeLongPress
        }

        @objc func handleHomeLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began else { return }
            GlassHaptics.select()
            onHomeLongPress?()
        }
    }
}


