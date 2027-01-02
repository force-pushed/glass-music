import SwiftUI

struct SleepTimerSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss

    private let options = [5, 15, 30, 45, 60, 90]
    /// 自定义定时分钟数
    @State private var customMinutesText = "30"

    var body: some View {
        let _ = theme.accent
        GlassNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if player.sleepTimerRemaining > 0 {
                        HStack(spacing: 14) {
                            Image(systemName: "moon.zzz.fill")
                                .font(.system(size: 25, weight: .medium))
                                .foregroundStyle(Color.glassAmber)
                                .frame(width: 52, height: 52)
                                .background(Color.glassAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                            VStack(alignment: .leading, spacing: 5) {
                                Text("当前定时")
                                    .font(GlassFont.appFont(13, .medium))
                                    .foregroundStyle(Color.glassComment)
                                Text(String(format: NSLocalizedString("剩余 %@", comment: ""), player.sleepTimerFormatted ?? "0:00"))
                                    .font(GlassFont.appFont(22, .bold, .monospaced))
                                    .foregroundStyle(Color.glassLabel)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { GlassPane(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("定时关闭播放")
                            .font(GlassFont.appFont(18, .bold))
                            .foregroundStyle(Color.glassLabel)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 10)], spacing: 10) {
                            ForEach(options, id: \.self) { minutes in
                                let active = isActive(minutes)
                                Button {
                                    player.startSleepTimer(minutes: minutes)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 9) {
                                        HStack {
                                            Image(systemName: "timer")
                                                .font(.system(size: 17, weight: .medium))
                                                .foregroundStyle(Color.glassAmber)
                                            Spacer(minLength: 0)
                                            if active {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 16, weight: .semibold))
                                                    .foregroundStyle(Color.glassAmber)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        Text(String(format: NSLocalizedString("%d 分钟后关闭", comment: ""), minutes))
                                            .font(GlassFont.appFont(14, .semibold))
                                            .foregroundStyle(Color.glassLabel)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                    .padding(12)
                                    .background { GlassPane(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(active ? Color.glassAmber.opacity(0.55) : .clear, lineWidth: 1)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(GlassPressButtonStyle())
                                .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("自定义时长")
                            .font(GlassFont.appFont(18, .bold))
                            .foregroundStyle(Color.glassLabel)
                        VStack(spacing: 16) {
                            HStack {
                                Text("分钟")
                                    .font(GlassFont.appFont(15, .medium))
                                    .foregroundStyle(Color.glassLabel)
                                Spacer()
                                TextField("分钟", text: $customMinutesText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                    .textFieldStyle(.roundedBorder)
                            }
                            Button {
                                let minutes = min(max(Int(customMinutesText) ?? 30, 1), 720)
                                player.startSleepTimer(minutes: minutes)
                                dismiss()
                            } label: {
                                Label("开始自定义定时", systemImage: "timer")
                                    .font(GlassFont.appFont(15, .semibold))
                                    .foregroundStyle(Color.glassAmber)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Color.glassAmber.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(GlassPressButtonStyle())
                        }
                        .padding(16)
                        .background { GlassPane(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
                    }

                    Button(role: .destructive) {
                        player.stopSleepTimer()
                        dismiss()
                    } label: {
                        Label("关闭定时", systemImage: "xmark.circle")
                            .font(GlassFont.appFont(15, .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 660)
                .frame(maxWidth: .infinity)
            }
            .background { GlassBackdrop(frosted: true) }
            .navigationTitle("睡眠定时")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func isActive(_ minutes: Int) -> Bool {
        guard let end = player.sleepTimerEndsAt else { return false }
        let remaining = end.timeIntervalSinceNow
        return remaining > 0 && remaining < TimeInterval(minutes * 60) + 5
    }
}
