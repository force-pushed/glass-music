import SwiftUI
import UIKit

// MARK: - 榜单 / 今日推荐详情页（深色编辑式布局）

/// 深色整页背景
struct MediaDetailBackground: View {
    var body: some View {
        Color(red: 0.07, green: 0.07, blue: 0.08)
            .ignoresSafeArea()
    }
}

/// 编辑式头图：宽幅封面与独立标题，不让复杂封面影响文字可读性。
struct MediaHeroHeader: View {
    let coverURL: URL?
    let title: String
    let subtitle: String
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                Rectangle().fill(Color.white.opacity(0.05))
                GeometryReader { proxy in
                    coverLayer
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            }
            .aspectRatio(1.45, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(subtitle)
                        .font(GlassFont.appFont(12, .semibold))
                    Text("·")
                    Text(glassSongCountText(count))
                        .font(GlassFont.appFont(12))
                }
                .foregroundStyle(.white.opacity(0.72))
                Text(title)
                    .font(GlassFont.appFont(30, .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .frame(maxWidth: 620, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 64)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var coverLayer: some View {
        if let coverURL {
            AsyncImage(url: coverURL) { phase in
                if case .success(let image) = phase {
                    // 有些专辑封面自带画框/留白（如《流星花园》OST 的金边），scaleToFill 后四周会露出一圈边
                    // —— 轻微放大裁掉边，让封面真正铺满 header
                    image.resizable().scaledToFill()
                        .scaleEffect(1.06)
                } else {
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [Color(red: 0.30, green: 0.34, blue: 0.58), Color(red: 0.56, green: 0.24, blue: 0.44)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "music.note")
                .font(.system(size: 96, weight: .light))
                .foregroundStyle(.white.opacity(0.30))
        }
    }
}

/// 操作栏：随机（圆）+ 播放（白色胶囊）+ 下载（圆）
struct MediaActionBar: View {
    @EnvironmentObject private var player: PlayerManager
    let songs: [Song]

    var body: some View {
        HStack(spacing: 12) {
            roundButton(systemName: "shuffle") {
                guard !songs.isEmpty else { return }
                GlassHaptics.tap()
                player.play(songs: songs, startAt: Int.random(in: 0..<songs.count))
            }
            Button {
                guard !songs.isEmpty else { return }
                GlassHaptics.tap()
                player.play(songs: songs, startAt: 0)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text("播放")
                        .font(GlassFont.appFont(16, .semibold))
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 16).fill(.white))
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.96))
            roundButton(systemName: "arrow.down") {
                downloadAll()
            }
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
    }

    private func roundButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6))
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.92))
        .accessibilityLabel(systemName == "shuffle" ? glassLocalized("随机播放", "Shuffle") : glassLocalized("下载全部", "Download all"))
    }

    private func downloadAll() {
        guard !songs.isEmpty else { return }
        let quality = ThirdPartyAudioQuality.downloadCurrent
        GlassHaptics.medium()
        ToastCenter.shared.show("开始下载 \(songs.count) 首（\(quality.displayName)）")
        Task {
            await MainActor.run { DownloadProgressCenter.shared.beginBatch(total: songs.count) }
            var ok = 0
            for song in songs {
                let result = await DownloadManager.shared.download(song: song, quality: quality)
                if case .success = result { ok += 1 }
            }
            await MainActor.run {
                DownloadProgressCenter.shared.endBatch()
                ToastCenter.shared.show(ok > 0 ? "已下载 \(ok) 首" : "下载失败，请检查网络后重试", duration: 3)
            }
        }
    }
}

/// 简介（左对齐）
struct MediaDetailDescription: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.white.opacity(0.75))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 16)
    }
}

/// 内联搜索行：放大镜 + 输入 + 星标（清空按钮）
struct MediaSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.55))
            TextField(glassLocalized("搜索歌曲", "Search songs"), text: $text)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .tint(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }
}

/// 分隔线
struct MediaDetailDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 20)
            .padding(.top, 16)
    }
}

extension View {
    /// iOS 16+：隐藏导航栏背景（让封面延伸到状态栏下方）
    @ViewBuilder
    func hideNavigationBarBackground() -> some View {
        if #available(iOS 16.0, *) {
            self.toolbarBackground(.hidden, for: .navigationBar)
        } else {
            self
        }
    }

    /// 完全隐藏系统导航栏（详情页改用自定义透明顶栏）
    @ViewBuilder
    func hideSystemNavigationBar() -> some View {
        if #available(iOS 16.0, *) {
            self.toolbar(.hidden, for: .navigationBar)
                .glassEnableInteractivePop()
                .glassRightEdgeSwipeBack()
        } else {
            self.navigationBarHidden(true)
                .glassEnableInteractivePop()
                .glassRightEdgeSwipeBack()
        }
    }
}

/// 详情页透明顶栏：左侧返回、右侧头像
struct MediaDetailTopBar: View {
    @ObservedObject private var avatarStore = ProfileAvatarStore.shared
    let avatarURL: URL?
    let onBack: () -> Void
    let onAvatar: () -> Void

    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background {
                        ZStack {
                            Circle().fill(.ultraThinMaterial)
                            Circle().fill(Color.black.opacity(0.22))
                        }
                    }
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.92))
            .accessibilityIdentifier("detail-back")

            Spacer()

            Button(action: onAvatar) {
                ZStack {
                    Circle().fill(Color.black.opacity(0.22))
                    if let image = ProfileAvatarStore.loadImage() {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .clipShape(Circle())
                    } else if let avatarURL {
                        AsyncImage(url: avatarURL) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFill()
                            } else {
                                avatarPlaceholderIcon
                            }
                        }
                        .clipShape(Circle())
                    } else {
                        avatarPlaceholderIcon
                    }
                }
                .frame(width: 44, height: 44)
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.92))
            .accessibilityIdentifier("detail-avatar")
        }
    }

    private var avatarPlaceholderIcon: some View {
        Image(systemName: "person.crop.circle.fill")
            .font(.system(size: 26))
            .foregroundStyle(.white.opacity(0.85))
    }
}

// Shared editorial collection components used by library and detail sheets.
struct CollectionEmptyCard: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Color.glassAmber)
                .frame(width: 48, height: 48)
                .background(Color.glassAmber.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            Text(LocalizedStringKey(text))
                .font(GlassFont.appFont(14, .medium))
                .foregroundStyle(Color.glassComment)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassPane(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
    }
}

struct CollectionIntro: View {
    @Environment(\.sizeCategory) private var sizeCategory
    let title: String
    let subtitle: String
    var coverURL: URL? = nil
    var icon: String = "music.note.list"
    var compact = false

    private var artworkSize: CGFloat { compact ? 56 : 96 }

    var body: some View {
        Group {
            if sizeCategory.isAccessibilityCategory {
                VStack(alignment: .leading, spacing: 12) {
                    artwork
                    details
                }
            } else {
                HStack(alignment: .center, spacing: 16) {
                    artwork
                    details
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(compact ? 10 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassSurface(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
    }

    private var artwork: some View {
        ZStack {
            CoverImage(url: coverURL, size: artworkSize, cornerRadius: compact ? 13 : 18)
            if coverURL == nil {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.glassAmber.opacity(0.13))
                Image(systemName: icon)
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Color.glassAmber)
            }
        }
        .frame(width: artworkSize, height: artworkSize)
        .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(GlassFont.appFont(compact ? 18 : 25, .bold))
                .foregroundStyle(Color.glassLabel)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(GlassFont.appFont(13, .medium))
                .foregroundStyle(Color.glassComment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
