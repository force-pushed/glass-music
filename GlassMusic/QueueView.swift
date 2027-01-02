import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let _ = theme.accent
        GlassNavigationStack {
            ZStack {
                GlassBackdrop(frosted: true)
                if player.queue.isEmpty {
                    EmptyStateView(icon: "music.note.list", text: "播放队列为空")
                } else {
                    List {
                        Section(glassLocalized("接下来 (\(player.queue.count) 首)", "Up Next (\(player.queue.count) songs)")) {
                            ForEach(Array(player.queue.enumerated()), id: \.element.identityKey) { index, song in
                                row(song, index: index)
                                    .listRowInsets(EdgeInsets(top: 3, leading: 20, bottom: 3, trailing: 20))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                            .onDelete { offsets in
                                let indices = offsets.map { $0 }
                                for index in indices.sorted(by: >) where player.queue.indices.contains(index) {
                                    player.removeFromQueue(at: index)
                                }
                            }
                        }
                    }
                    .glassScrollContentBackgroundHidden()
                    .listStyle(.plain)
                    .environment(\.defaultMinListRowHeight, 1)
                }
            }
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("queue-close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            player.clearQueue()
                        } label: {
                            Label("清空队列", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ song: Song, index: Int) -> some View {
        let isCurrent = index == player.currentIndex
        HStack(spacing: 12) {
            Text(String(format: "%02d", index + 1))
                .font(GlassFont.appFont(12, .medium, .monospaced))
                .foregroundStyle(isCurrent ? Color.glassAmber : Color.glassComment)
                .frame(width: 26, alignment: .leading)
                .accessibilityHidden(true)
            CoverImage(url: song.coverURL, size: 50, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.name)
                    .font(GlassFont.appFont(16, isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? Color.glassAmber : Color.glassLabel)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                Text(song.artists)
                    .font(GlassFont.appFont(13))
                    .foregroundStyle(Color.glassComment)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            if isCurrent {
                if player.isPlaying {
                    NowPlayingIndicator()
                } else {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.glassAmber)
                }
            } else {
                Text(song.formattedDuration)
                    .font(GlassFont.appFont(12, .regular, .monospaced))
                    .foregroundStyle(Color.glassComment)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background {
            if isCurrent {
                GlassPane(shape: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.glassAmber.opacity(0.5), lineWidth: 1)
                    }
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.glassCard.opacity(0.34))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .onTapGesture {
            if player.queue.indices.contains(index) {
                player.playQueueIndex(index)
            }
        }
    }
}
