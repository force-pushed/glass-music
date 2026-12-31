import SwiftUI
import UIKit

/// 从各标签内部取得同一条 UITabBar。保留系统选中胶囊、滚动收起及底部播放配件。
struct TabBarAppearanceConfigurator: UIViewControllerRepresentable {
    let feedback: NativeTabFeedback
    let tabs: [RootTab]
    let showHomeMenu: Binding<Bool>

    func makeUIViewController(context: Context) -> Probe {
        let probe = Probe()
        probe.view.isUserInteractionEnabled = false
        probe.view.backgroundColor = .clear
        return probe
    }

    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.configure = { [weak feedback] bar in
            feedback?.attach(to: bar, tabs: tabs, showHomeMenu: showHomeMenu)
        }
        DispatchQueue.main.async { [weak probe] in probe?.apply() }
    }

    final class Probe: UIViewController {
        var configure: ((UITabBar) -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        func apply() {
            guard let bar = tabBarController?.tabBar else { return }
            configure?(bar)
        }
    }
}

@MainActor
final class NativeTabFeedback: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    private weak var bar: UITabBar?
    private weak var animatedLayer: CALayer?
    private var tabs: [RootTab] = []
    private var menu: Binding<Bool>?
    private static let motionKey = "glass.tab.selection"

    private lazy var longPress: UILongPressGestureRecognizer = {
        let press = UILongPressGestureRecognizer(target: self, action: #selector(homePressed(_:)))
        press.minimumPressDuration = 0.45
        press.delegate = self
        return press
    }()

    func attach(to bar: UITabBar, tabs: [RootTab], showHomeMenu: Binding<Bool>) {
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
        self.bar = bar
        bar.addGestureRecognizer(longPress)
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        appearance.shadowColor = .clear
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.isTranslucent = true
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
