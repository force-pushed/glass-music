import SwiftUI

enum QRStatus: Equatable {
    case loading
    case waiting
    case scanned
    case success
    case expired
    case error(String)
}

struct LoginView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var auth: AuthStore

    @State private var key: String?
    @State private var status: QRStatus = .loading
    @State private var timer: Timer?
    @Environment(\.dismiss) private var dismiss

    /// 登录方式：电脑版网页登录为默认（扫码 / 手机号 / 邮箱均可），扫码登录作为备选
    enum LoginMode: String, CaseIterable, Identifiable {
        case web = "网页登录"
        case qr = "扫码登录"
        var id: String { rawValue }
    }

    @State private var mode: LoginMode = .web

    var body: some View {
        let _ = theme.accent
        ZStack {
            GlassBackdrop(frosted: true)
            VStack(spacing: 14) {
                LoginPlatformHeading(imageName: "BrandNetease", title: glassLocalized("登录网易云音乐", "Sign in to NetEase Cloud Music")) {
                    dismiss()
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                Picker("登录方式", selection: $mode) {
                    ForEach(LoginMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)

                switch mode {
                case .web:
                    // 面板登录成功后会自行 dismiss 本 sheet
                    NetEaseWebLoginPanel {}
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .qr:
                    qrBody
                }
            }
        }
        .onAppear { if mode == .qr { startLogin() } }
        .onChange(of: mode) { newMode in
            if newMode == .qr {
                startLogin()
            } else {
                timer?.invalidate()
            }
        }
        .onDisappear { timer?.invalidate() }
    }

    /// 扫码登录界面
    private var qrBody: some View {
        LoginQRCard(title: "登录网易云音乐，同步你的歌单") {
            qrArea
        } status: {
            statusView
        }
    }

    @ViewBuilder
    private var qrArea: some View {
        ZStack {
            if let key {
                QRCodeView(text: NetEaseAPI.shared.qrLoginURL(key: key))
            } else {
                GlassLoader(size: .compact)
            }
            if status == .expired || isError {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(.system(size: 34))
                    Text(isError ? errorText : "二维码已过期")
                        .font(GlassFont.appFont(13))
                    GlassButton(title: "刷新", systemName: "arrow.clockwise", prominent: true) {
                        startLogin()
                    }
                }
                .foregroundStyle(Color.white)
                .frame(width: 210, height: 210)
                .background(.black.opacity(0.78))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var statusView: some View {
        Group {
            switch status {
            case .loading:
                Text("正在生成二维码…")
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.glassComment)
            case .waiting:
                Label("请使用网易云音乐 App 扫码", systemImage: "qrcode.viewfinder")
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.glassComment)
            case .scanned:
                Label("已扫码，请在手机上确认登录", systemImage: "checkmark.circle")
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.glassSage)
            case .success:
                Label("登录成功，正在同步歌单…", systemImage: "checkmark.seal.fill")
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.glassSage)
            case .expired:
                Text("二维码已过期")
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.glassComment)
            case .error(let message):
                Text(message)
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.red.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(minHeight: 44)
    }

    private var isError: Bool {
        if case .error = status { return true }
        return false
    }

    private var errorText: String {
        if case .error(let message) = status { return message }
        return ""
    }

    // MARK: - 登录流程

    private func startLogin() {
        timer?.invalidate()
        timer = nil
        status = .loading
        Task {
            do {
                let newKey = try await NetEaseAPI.shared.qrKey()
                await MainActor.run {
                    key = newKey
                    status = .waiting
                    startPolling(key: newKey)
                }
            } catch {
                await MainActor.run {
                    status = .error(error.localizedDescription)
                }
            }
        }
    }

    private func startPolling(key: String) {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task {
                do {
                    let code = try await NetEaseAPI.shared.qrCheck(key: key)
                    await MainActor.run {
                        handle(code)
                    }
                } catch {
                    // 网络抖动：跳过本次轮询，等待下一次
                }
            }
        }
    }

    private func handle(_ code: Int) {
        switch code {
        case 800:
            timer?.invalidate()
            timer = nil
            status = .expired
        case 802:
            status = .scanned
        case 803:
            timer?.invalidate()
            timer = nil
            status = .success
            Task {
                do {
                    try await auth.finishLogin()
                    // 登录成功：二维码区域自动收起，无需手动下拉关闭
                    dismiss()
                } catch {
                    status = .error(error.localizedDescription)
                }
            }
        default:
            if status == .scanned {
                status = .waiting
            }
        }
    }
}

// Shared login presentation. Credentials, validation and polling remain owned
// by each platform panel.
struct LoginPlatformHeading: View {
    let imageName: String
    let title: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(imageName)
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(title))
                .font(GlassFont.appFont(21, .bold))
                .foregroundStyle(Color.glassLabel)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Button {
                GlassHaptics.tap()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.glassLabel)
                    .frame(width: 44, height: 44)
                    .background { GlassPane(shape: Circle()) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.9))
            .accessibilityLabel(Text(glassLocalized("关闭", "Close")))
        }
    }
}

struct LoginQRCard<Code: View, Status: View>: View {
    let title: String
    let code: Code
    let status: Status

    init(title: String, @ViewBuilder code: () -> Code, @ViewBuilder status: () -> Status) {
        self.title = title
        self.code = code()
        self.status = status()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(Color.glassAmber)
                        .frame(width: 44, height: 44)
                        .background(Color.glassAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(title))
                        .font(GlassFont.appFont(16, .semibold))
                        .foregroundStyle(Color.glassLabel)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                code
                    .frame(width: 220, height: 220)
                    .padding(10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Divider().overlay(Color.glassComment.opacity(0.12))
                status
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: 420)
            .background { GlassPane(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .glassScrollIndicatorsHidden()
    }
}

struct LoginInstructionCard: View {
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.glassAmber)
                .accessibilityHidden(true)
            Text(text)
                .font(GlassFont.appFont(13))
                .foregroundStyle(Color.glassComment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background { GlassSurface(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
        .padding(.horizontal, 20)
    }
}
