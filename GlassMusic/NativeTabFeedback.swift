import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 从各标签内部取得同一条 UITabBar。保留系统选中胶囊、滚动收起及底部播放配件。
struct TabBarAppearanceConfigurator: UIViewControllerRepresentable {
    let feedback: NativeTabFeedback
    let tabs: [RootTab]
    let showHomeMenu: Binding<Bool>
    let captureTransitions: Bool

    func makeUIViewController(context: Context) -> Probe {
        let probe = Probe()
        probe.view.isUserInteractionEnabled = false
        probe.view.backgroundColor = .clear
        return probe
    }

    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.configure = { [weak feedback] controller in
            feedback?.attach(to: controller, tabs: tabs, showHomeMenu: showHomeMenu, captureTransitions: captureTransitions)
        }
        DispatchQueue.main.async { [weak probe] in probe?.apply() }
    }

    final class Probe: UIViewController {
        var configure: ((UITabBarController) -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        func apply() {
            guard let controller = tabBarController else { return }
            configure?(controller)
        }
    }
}

@MainActor
final class NativeTabFeedback: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    private weak var controller: UITabBarController?
    private weak var bar: UITabBar?
    private weak var animatedLayer: CALayer?
    private var tabs: [RootTab] = []
    private var menu: Binding<Bool>?
    private var captureTransitions = false
    private var preflight: (tab: RootTab, time: TimeInterval, image: UIImage)?
    private lazy var touchProbe: TabTouchProbe = {
        let probe = TabTouchProbe(target: nil, action: nil)
        probe.cancelsTouchesInView = false
        probe.delaysTouchesBegan = false
        probe.delaysTouchesEnded = false
        probe.onDown = { [weak self] point in self?.prepareOutgoing(at: point) }
        return probe
    }()
    private static let motionKey = "glass.tab.selection"

    private lazy var longPress: UILongPressGestureRecognizer = {
        let press = UILongPressGestureRecognizer(target: self, action: #selector(homePressed(_:)))
        press.minimumPressDuration = 0.45
        press.delegate = self
        return press
    }()

    func attach(to controller: UITabBarController, tabs: [RootTab], showHomeMenu: Binding<Bool>, captureTransitions: Bool) {
        self.controller = controller
        self.tabs = tabs
        self.captureTransitions = captureTransitions
        if !captureTransitions { preflight = nil }
        let bar = controller.tabBar
        guard #available(iOS 26, *) else {
            bar.isHidden = true
            bar.isTranslucent = true
            return
        }

        self.tabs = tabs
        menu = showHomeMenu
        bar.tintColor = UIColor.glassAmber
        guard self.bar !== bar else { return }
        self.bar?.removeGestureRecognizer(longPress)
        self.bar?.removeGestureRecognizer(touchProbe)
        self.bar = bar
        bar.addGestureRecognizer(longPress)
        bar.addGestureRecognizer(touchProbe)
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        appearance.shadowColor = .clear
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.isTranslucent = true
    }

    /// One ephemeral raster of the outgoing viewport. Never capture the root window,
    /// tab bar or floating accessory, and never write the snapshot to disk. A missing
    /// or already detached controller simply falls back to the incoming animation.
    func capturePage(tab: RootTab) -> UIImage? {
        let cached = preflight
        preflight = nil
        if let cached, cached.tab == tab,
           ProcessInfo.processInfo.systemUptime - cached.time < 0.8 {
            return cached.image
        }
        return renderPage(tab: tab)
    }

    /// The system may switch its selected controller before SwiftUI's binding
    /// setter runs. Observe touch-down without recognizing a gesture, and capture
    /// only when the touch starts in a different visible tab's hit frame.
    private func prepareOutgoing(at point: CGPoint) {
        guard captureTransitions, let controller, let bar,
              tabs.indices.contains(controller.selectedIndex) else { return }
        let index = controller.selectedIndex
        let icons = iconViews(in: bar)
        let target = tabs.indices.first { target in
            if icons.indices.contains(target) {
                return icons[target].convert(icons[target].bounds, to: bar)
                    .insetBy(dx: -20, dy: -22).contains(point)
            }
            guard let items = bar.items, items.indices.contains(target), let screen = bar.window?.screen else { return false }
            let frame = items[target].accessibilityFrame
            return !frame.isEmpty && frame.contains(bar.convert(point, to: screen.coordinateSpace))
        }
        guard let target, target != index else { return }
        let tab = tabs[index]
        if let image = renderPage(tab: tab) {
            let stamp = ProcessInfo.processInfo.systemUptime
            preflight = (tab, stamp, image)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                if self?.preflight?.time == stamp { self?.preflight = nil }
            }
        }
    }

    private func renderPage(tab: RootTab) -> UIImage? {
        guard let controller, let index = tabs.firstIndex(of: tab),
              let controllers = controller.viewControllers, controllers.count == tabs.count, controllers.indices.contains(index),
              let view = controllers[index].viewIfLoaded, view.window != nil else { return nil }
        let area = view.safeAreaLayoutGuide.layoutFrame.intersection(view.bounds)
        guard !area.isNull, area.width > 20, area.height > 20 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(1.5, view.window?.screen.scale ?? 1)
        format.opaque = false
        // Scroll-based pages contain the actual foreground in a UIKit scroll view,
        // so prefer that transparent layer instead of moving a flattened wallpaper.
        // Search may have additional chrome outside its scroll view; use the page
        // viewport when no scroll layer covers almost the entire content area.
        func visibleScrolls(in candidate: UIView) -> [UIScrollView] {
            guard !candidate.isHidden, candidate.alpha > 0.01 else { return [] }
            let own = (candidate as? UIScrollView).map { [$0] } ?? []
            return own + candidate.subviews.flatMap { visibleScrolls(in: $0) }
        }
        let scroll = visibleScrolls(in: view).first { scroll in
            let frame = scroll.convert(scroll.bounds, to: view)
            let visible = frame.intersection(area)
            return !visible.isNull && visible.width >= area.width * 0.95 &&
                visible.height >= area.height * 0.95
        }
        let renderer = UIGraphicsImageRenderer(size: area.size, format: format)
        var drawn = false
        let image = renderer.image { context in
            if let scroll {
                let frame = scroll.convert(scroll.bounds, to: view)
                context.cgContext.translateBy(x: frame.minX - area.minX, y: frame.minY - area.minY)
                drawn = scroll.drawHierarchy(in: CGRect(origin: .zero, size: scroll.bounds.size), afterScreenUpdates: false)
            } else {
                context.cgContext.translateBy(x: -area.minX, y: -area.minY)
                drawn = view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
            }
        }
        return drawn ? image : nil
    }

    func select(index: Int, reduceMotion: Bool, speed: Double) {
        animatedLayer?.removeAnimation(forKey: Self.motionKey)
        guard !reduceMotion, let bar, bar.window != nil, !bar.isHidden else { return }
        // 系统有时将图标合并渲染。无法可靠定位单个图标时，只给底栏一次轻微回弹。
        let icons = iconViews(in: bar)
        let icon = icons.indices.contains(index) ? icons[index] : nil
        let layer = icon?.layer ?? bar.layer
        let motion = CAKeyframeAnimation(keyPath: "transform")
        motion.isAdditive = true
        motion.duration = 0.36 / speed
        motion.keyTimes = [0, 0.17, 0.48, 0.78, 1]
        let lift: CGFloat = icon == nil ? 1.4 : 3.5
        let pulse: CGFloat = icon == nil ? 0 : 0.11
        let frames: [(CGFloat, CGFloat)] = [(0, 1), (0.25 * lift, 1 - pulse * 0.5),
                                            (-lift, 1 + pulse), (0.08 * lift, 1 - pulse * 0.12), (0, 1)]
        motion.values = frames.map { y, scale in
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeTranslation(0, y, 0), scale, scale, 1))
        }
        motion.calculationMode = .cubic
        layer.add(motion, forKey: Self.motionKey)
        animatedLayer = layer
    }

    /// 只在四个标签都有独立图标时使用其位置，避免给播放配件的按钮加动效。
    private func iconViews(in bar: UITabBar) -> [UIImageView] {
        var icons: [UIImageView] = []
        func collect(_ view: UIView) {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            if let icon = view as? UIImageView, icon.image != nil,
               (14...44).contains(icon.bounds.width), (14...44).contains(icon.bounds.height),
               bar.bounds.intersects(icon.convert(icon.bounds, to: bar)) {
                icons.append(icon)
            }
            for child in view.subviews { collect(child) }
        }
        collect(bar)
        guard icons.count == tabs.count else { return [] }
        let rtl = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        return icons.sorted { a, b in
            let x = a.convert(a.bounds, to: bar).midX
            let y = b.convert(b.bounds, to: bar).midX
            return rtl ? x > y : x < y
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let bar, let index = tabs.firstIndex(of: .discover) else { return false }
        let point = gestureRecognizer.location(in: bar)
        let icons = iconViews(in: bar)
        if icons.indices.contains(index) {
            let nearest = icons.indices.min { a, b in
                abs(icons[a].convert(icons[a].bounds, to: bar).midX - point.x)
                    < abs(icons[b].convert(icons[b].bounds, to: bar).midX - point.x)
            }
            let frame = icons[index].convert(icons[index].bounds, to: bar)
            return nearest == index && abs(frame.midY - point.y) < 38
        }
        guard let items = bar.items, items.indices.contains(index) else { return false }
        let frame = items[index].accessibilityFrame
        guard let screen = bar.window?.screen else { return false }
        return !frame.isEmpty && frame.contains(bar.convert(point, to: screen.coordinateSpace))
    }

    @objc private func homePressed(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        GlassHaptics.select()
        menu?.wrappedValue = true
    }
}


/// A passive touch observer; it fails immediately and cannot steal system
/// selection, dragging, or accessibility behavior from UITabBar.
private final class TabTouchProbe: UIGestureRecognizer {
    var onDown: ((CGPoint) -> Void)?
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first, let view { onDown?(touch.location(in: view)) }
        state = .failed
    }
}
