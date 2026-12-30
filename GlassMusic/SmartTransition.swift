import AVFoundation
import Foundation

/// 平均功率只在内存中滚动更新，不保留原始音频。最近约 250 ms 与近 8 s 的电平比较。
struct TransitionEnergy {
    private var recent = 0.0
    private var reference = 0.0
    private var sampledSeconds = 0.0

    mutating func record(power: Double, seconds: Double) {
        guard power.isFinite, power >= 0, seconds.isFinite, seconds > 0 else { return }
        if sampledSeconds == 0 {
            recent = power
            reference = power
        } else {
            recent += (power - recent) * (1 - exp(-seconds / 0.25))
            reference += (power - reference) * (1 - exp(-seconds / 8))
        }
        sampledSeconds += seconds
    }

    /// 尾声已经减弱时提早衔接，仍在强奏时只做短过渡。没有 PCM 数据时采用保守值。
    var overlapSeconds: Double {
        guard sampledSeconds >= 1, reference > 0.000001 else { return 1.6 }
        let dropDB = 10 * log10(reference / max(recent, 0.00000001))
        return 1.2 + 2.6 * min(1, max(0, (dropDB - 2) / 16))
    }
}

enum TransitionCurve {
    /// 返回媒体时间，避免倍速播放改变实际听到的过渡长度。
    static func window(outgoing: Double, incoming: Double, rate: Double, energy: TransitionEnergy) -> Double? {
        guard outgoing.isFinite, incoming.isFinite, rate.isFinite, rate > 0,
              min(outgoing, incoming) >= 10 else { return nil }
        return min(energy.overlapSeconds * rate, min(outgoing, incoming) * 0.2)
    }

    static func gains(progress: Double) -> (outgoing: Float, incoming: Float) {
        guard progress.isFinite else { return (1, 0) }
        let angle = min(1, max(0, progress)) * .pi / 2
        return (Float(cos(angle)), Float(sin(angle)))
    }
}

/// 仅在尾声预热一台播放器。原曲保持主播放器身份，直到它真正结束，再移交已经响起的下一首。
final class SmartTransition {
    let songID: String
    let resolvedAt: Date
    private weak var outgoing: AVPlayer?
    private let incoming: AVPlayer
    private var timer: Timer?
    private enum Phase { case idle, priming, ready, mixing, finished }
    private var phase: Phase = .idle
    private var fadeStart: Double?

    init(songID: String, resolvedAt: Date, outgoing: AVPlayer, item: AVPlayerItem) {
        self.songID = songID
        self.resolvedAt = resolvedAt
        self.outgoing = outgoing
        item.preferredForwardBufferDuration = 6
        incoming = AVPlayer(playerItem: item)
        incoming.automaticallyWaitsToMinimizeStalling = false
        incoming.volume = 0
    }

    deinit { cancel() }

    func update(duration: Double, remaining: Double, rate: Double, energy: TransitionEnergy) {
        guard phase == .idle || phase == .ready, incoming.status == .readyToPlay,
              let item = incoming.currentItem, item.status == .readyToPlay,
              let window = TransitionCurve.window(outgoing: duration, incoming: item.duration.seconds,
                                                  rate: rate, energy: energy) else { return }
        if phase == .idle {
            phase = .priming
            incoming.preroll(atRate: Float(rate)) { [weak self] success in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.phase == .priming else { return }
                    if success {
                        self.phase = .ready
                    } else {
                        self.cancel()
                    }
                }
            }
            return
        }
        guard remaining <= window, remaining >= 0.45 * rate else { return }
        phase = .mixing
        incoming.playImmediately(atRate: Float(rate))
        // 只在两首歌曲重叠的几秒内刷新增益，以媒体进度为准，不依赖定时器的准确度。
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            self?.mix(duration: duration)
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func mix(duration: Double) {
        guard let outgoing, phase == .mixing else { return }
        let now = outgoing.currentTime().seconds
        guard now.isFinite else { return }
        guard incoming.timeControlStatus == .playing else {
            // 预热后仍可能缓冲。只有下一首确实开始播放才降低原曲音量。
            if fadeStart != nil || incoming.currentItem?.status == .failed { cancel() }
            return
        }
        if fadeStart == nil { fadeStart = now }
        guard let start = fadeStart else { return }
        let gains = TransitionCurve.gains(progress: (now - start) / max(0.01, duration - start))
        outgoing.volume = gains.outgoing
        incoming.volume = gains.incoming
    }

    func takePlayer() -> AVPlayer? {
        guard phase == .mixing, incoming.timeControlStatus == .playing,
              incoming.currentItem?.status == .readyToPlay else { return nil }
        finish()
        incoming.currentItem?.preferredForwardBufferDuration = 0
        incoming.volume = 1
        return incoming
    }

    func cancel() {
        guard phase != .finished else { return }
        finish()
        incoming.cancelPendingPrerolls()
        incoming.pause()
        incoming.replaceCurrentItem(with: nil)
    }

    private func finish() {
        phase = .finished
        timer?.invalidate()
        timer = nil
        outgoing?.volume = 1
    }
}
