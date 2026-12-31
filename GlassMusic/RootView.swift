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
    @MotionRate private var motionRate
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared
    @AppStorage("glass.themeMode") private var themeModeRaw = GlassThemeMode.system.rawValue
    @StateObject private var tabOrderStore = TabOrderStore.shared

    @Environment(\.layoutDirection) private var layoutDirection
    @State private var selection: RootTab = .discover
    @State private var pageChange = TabPageChange()
    @AppStorage(PageTransitionStyle.key) private var transitionRaw = PageTransitionStyle.initial.rawValue
    @State private var pageMotion: TabPageMotion?
    @StateObject private var tabFeedback = NativeTabFeedback()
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

    private func selectTab(_ tab: RootTab) {
        guard tab != selection else { return }
        let tabs = orderedTabs
        let style = PageTransitionStyle.resolve(transitionRaw)
        let rtl = layoutDirection == .rightToLeft
        pageChange.move(from: selection, to: tab, tabs: tabs, rightToLeft: rtl)
        if !reduceMotion, style != .stagger, let index = tabs.firstIndex(of: tab) {
            pageMotion = TabPageMotion(change: pageChange, style: style, speed: motionRate,
                                       source: PageTransitionStyle.source(index: index, count: tabs.count, rightToLeft: rtl),
                                       outgoing: tabFeedback.capturePage(tab: selection))
        } else {
            pageMotion = nil
        }
        selection = tab
    }

    var body: some View {
        let _ = theme.accent
        let tabs = orderedTabs
        let rootTabs = TabView(selection: Binding(get: { selection }, set: selectTab)) {
            ForEach(tabs) { tab in
                tabContent(tab)
                    .environment(\.tabPageChange, tab == selection && pageMotion == nil &&
                                 PageTransitionStyle.resolve(transitionRaw) == .stagger ? pageChange : TabPageChange())
                    .environment(\.tabPageMotion, tab == selection ? pageMotion : nil)
                    .background {
                        TabBarAppearanceConfigurator(feedback: tabFeedback, tabs: tabs,
                                                     showHomeMenu: $showHomePlatformMenu,
                                                     captureTransitions: !reduceMotion && PageTransitionStyle.resolve(transitionRaw) != .stagger)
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
        .onChange(of: selection) { tab in
            if #available(iOS 26, *), let index = tabs.firstIndex(of: tab) {
                tabFeedback.select(index: index, reduceMotion: reduceMotion, speed: motionRate)
            }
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
        .task(id: pageMotion?.change.sequence) {
            guard let event = pageMotion else { return }
            do {
                try await Task.sleep(nanoseconds: UInt64((event.style.duration(rate: event.speed) + 0.20) * 1_000_000_000))
            } catch { return }
            guard !Task.isCancelled, pageMotion?.change.sequence == event.change.sequence else { return }
            pageMotion = nil
        }
        .onChange(of: transitionRaw) { _ in pageMotion = nil }
        .onChange(of: reduceMotion) { enabled in if enabled { pageMotion = nil } }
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
                pageMotion = nil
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

            FloatingTabBar(
                tabs: orderedTabs,
                selection: selection,
                labelsVisible: tabLabelsVisible,
                cornerRadius: CGFloat(legacyTabCornerRadius),
                tint: isNativeClean ? .red : .glassAmber,
                onHomeLongPress: { showHomePlatformMenu = true }
            ) { tab in
                guard selection != tab else { return }
                GlassHaptics.select()
                selectTab(tab)
            }
            .frame(width: legacyTabResolvedWidth)
        }
        .animation(reduceMotion ? nil : GlassMotion.settle.speed(motionRate), value: player.currentSong != nil)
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
    @MotionRate private var motionRate
    @ObservedObject private var appleLayout = AppleMusicLayoutStore.shared
    @Binding var isPresented: Bool
    @GestureState private var drag: CGFloat = 0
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
                    .animation(reduceMotion || drag != 0 ? nil : GlassMotion.settle.speed(motionRate), value: drag != 0)
                    .simultaneousGesture(dismissGesture(in: hitArea))
            }
        }
    }

    private func dismissGesture(in hitArea: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { value, offset, transaction in
                transaction.animation = nil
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
