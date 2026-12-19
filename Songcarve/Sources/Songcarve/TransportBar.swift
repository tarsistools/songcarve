import SwiftUI
import SongcarveCore

struct TransportBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    var body: some View {
        VStack(spacing: 11) {
            if player.isStemMode {
                StemsMixerBar()
            }
            WaveformRow(song: song)
            HStack(spacing: 12) {
                loopGroup
                Spacer(minLength: 4)
                transportGroup
                Spacer(minLength: 4)
                tempoGroup
            }
            HStack(spacing: 14) {
                keyGroup
                Spacer(minLength: 4)
                hint
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.panel.opacity(0.9))
        )
        .decoFrame(corner: 18)
    }

    // MARK: Loop

    private var loopGroup: some View {
        HStack(spacing: 7) {
            ChipButton(icon: "repeat", title: T("Bucle"),
                       active: model.loopRange != nil,
                       help: T("Repetir el compás actual (L). Vuelve a pulsarlo para quitar la repetición")) {
                model.toggleLoop()
            }
            if let range = model.loopRange {
                HStack(spacing: 5) {
                    Image(systemName: "repeat.1")
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundStyle(Theme.cyan)
                    Text(TF("Compás %d", (model.loopedBar ?? 0) + 1))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("\(formatTime(range.lowerBound))–\(formatTime(range.upperBound))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textFaint)
                        .monospacedDigit()
                    Button {
                        model.clearLoop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(Theme.textDim)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help(T("Quitar repetición"))
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.cyan.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.cyan.opacity(0.30), lineWidth: 1))
            }
        }
    }

    // MARK: Transport

    private var transportGroup: some View {
        HStack(spacing: 12) {
            IconButton(systemName: "backward.end.fill", help: T("Compás anterior (←)"), size: 36) {
                model.stepBar(-1)
            }
            PlayButton(song: song)
            IconButton(systemName: "forward.end.fill", help: T("Compás siguiente (→)"), size: 36) {
                model.stepBar(1)
            }
        }
    }

    // MARK: Tempo

    private var tempoGroup: some View {
        HStack(spacing: 8) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(T("TEMPO"))
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(Theme.textFaint)
                Text(String(format: "%.0f BPM", (song.analysis?.bpm ?? 120) * player.rate))
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .monospacedDigit()
            }
            StepControl(
                value: String(format: "%.2f×", player.rate),
                minusHelp: T("Más lento (−0.05×)"),
                plusHelp: T("Más rápido (+0.05×)"),
                canMinus: player.rate > 0.5001,
                canPlus: player.rate < 1.4999,
                onMinus: { model.setRate(player.rate - 0.05) },
                onPlus: { model.setRate(player.rate + 0.05) },
                onReset: { model.setRate(1.0) },
                resetHelp: T("Velocidad normal (1.00×) · mantiene el tono"),
                isModified: abs(player.rate - 1.0) > 0.001
            )
        }
    }

    // MARK: Key settings

    private var keyGroup: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Text(T("Transporte"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
                StepControl(
                    value: song.transpose == 0 ? "0" : (song.transpose > 0 ? "+\(song.transpose)" : "\(song.transpose)"),
                    minusHelp: T("Bajar un semitono (↓)"),
                    plusHelp: T("Subir un semitono (↑)"),
                    canMinus: song.transpose > -11,
                    canPlus: song.transpose < 11,
                    onMinus: { model.transpose(by: -1) },
                    onPlus: { model.transpose(by: 1) },
                    onReset: { model.setTranspose(0) },
                    resetHelp: T("Tono original"),
                    isModified: song.transpose != 0
                )
            }
            HStack(spacing: 7) {
                Text(T("Cejilla"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
                StepControl(
                    value: "\(song.capo)",
                    minusHelp: T("Quitar cejilla"),
                    plusHelp: T("Subir cejilla (los acordes mostrados bajan de tono)"),
                    canMinus: song.capo > 0,
                    canPlus: song.capo < 11,
                    onMinus: { model.capo(by: -1) },
                    onPlus: { model.capo(by: 1) },
                    onReset: { model.capo(by: -song.capo) },
                    resetHelp: T("Sin cejilla"),
                    isModified: song.capo != 0
                )
            }
            if song.transpose != 0 || song.capo != 0 {
                Button(T("Restablecer")) {
                    model.resetKeySettings()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.cyan)
                .help(T("Volver al tono original y sin cejilla"))
            }
        }
    }

    private var hint: some View {
        Group {
            if model.editMode {
                Text(T("Modo edición: haz clic en un tiempo para cambiar su acorde"))
                    .foregroundStyle(Theme.amber.opacity(0.95))
            } else {
                Text(T("Espacio: reproducir · ←/→: compás · L: bucle · clic en un tiempo: ir"))
                    .foregroundStyle(Theme.textFaint)
            }
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

// MARK: - Play button

struct PlayButton: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    private var countInNumber: Int {
        let bpm = max(40, song.analysis?.bpm ?? 120)
        let interval = (60.0 / bpm) / max(0.5, player.rate)
        return max(1, Int(ceil(player.countInRemaining / interval)))
    }

    var body: some View {
        Button {
            model.togglePlay()
        } label: {
            ZStack {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 52, height: 52)
                    .overlay(Circle().stroke(Theme.brassBright.opacity(0.85), lineWidth: 1.4).padding(2))
                    .shadow(color: Color.black.opacity(0.5), radius: 10, x: 0, y: 5)
                    .shadow(color: Theme.brass.opacity(0.3), radius: 12, x: 0, y: 2)
                if player.isCountingIn {
                    Circle()
                        .stroke(Theme.paper.opacity(0.35), lineWidth: 3)
                        .frame(width: 52, height: 52)
                    Text("\(countInNumber)")
                        .font(.decoDisplay(23))
                        .foregroundStyle(Theme.paper)
                        .monospacedDigit()
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .heavy))
                        .foregroundStyle(Theme.paper)
                        .offset(x: player.isPlaying ? 0 : 1.5)
                }
            }
            .frame(width: 56, height: 56)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(T(player.isPlaying ? "Pausar (Espacio)" : "Reproducir (Espacio)"))
    }
}

// MARK: - Step control

struct StepControl: View {
    let value: String
    var minusHelp: String = "−"
    var plusHelp: String = "+"
    var canMinus: Bool = true
    var canPlus: Bool = true
    var onMinus: () -> Void
    var onPlus: () -> Void
    var onReset: (() -> Void)? = nil
    var resetHelp: String = "Restablecer"
    var isModified: Bool = false
    var valueWidth: CGFloat = 50

    var body: some View {
        HStack(spacing: 2) {
            stepButton("minus", enabled: canMinus, action: onMinus, help: minusHelp)
            Group {
                if let onReset {
                    Button(action: onReset) {
                        valueLabel
                    }
                    .buttonStyle(.plain)
                    .help(resetHelp)
                } else {
                    valueLabel
                }
            }
            stepButton("plus", enabled: canPlus, action: onPlus, help: plusHelp)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    private var valueLabel: some View {
        Text(value)
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(isModified ? Theme.cyan : Theme.text)
            .frame(minWidth: valueWidth, minHeight: 28)
            .contentShape(Rectangle())
    }

    private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void, help: String) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .heavy))
                .foregroundStyle(enabled ? Theme.text.opacity(0.9) : Theme.textFaint.opacity(0.45))
                .frame(width: 27, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(enabled ? 0.065 : 0.02)))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }
}

// MARK: - Waveform

struct WaveformRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    var body: some View {
        HStack(spacing: 10) {
            Text(formatTime(player.currentTime))
                .font(.decoDisplay(14))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .frame(width: 42, alignment: .trailing)
            WaveformSeekView(
                peaks: song.analysis?.waveform ?? [],
                duration: max(0.1, song.duration),
                isAnimating: player.isPlaying,
                playheadAt: { now in player.playheadTime(at: now) },
                loopRange: model.loopRange,
                onSeek: { t in model.seek(to: t) }
            )
            .frame(height: 50)
            Text(formatTime(song.duration))
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textDim)
                .frame(width: 42, alignment: .leading)
        }
    }
}

struct WaveformSeekView: View {
    let peaks: [Float]
    let duration: Double
    let isAnimating: Bool
    /// Returns the song position (seconds) at a given monotonic host time. During playback this is read
    /// from the audio render clock, so the cursor stays locked to what is being heard.
    let playheadAt: (Double) -> Double
    let loopRange: ClosedRange<Double>?
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.035))
                if let loop = loopRange {
                    let x0 = CGFloat(loop.lowerBound / duration) * w
                    let x1 = CGFloat(loop.upperBound / duration) * w
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.cyan.opacity(0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(Theme.cyan.opacity(0.55), lineWidth: 1)
                        )
                        .frame(width: max(3, x1 - x0), height: h - 8)
                        .offset(x: x0, y: 4)
                }
                // The playhead runs on its own display-synced timeline so it stays smooth at 60 fps
                // without re-rendering the rest of the interface every frame.
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isAnimating)) { timeline in
                    let hostTime = displayHostTime(for: timeline)
                    let currentTime = playheadAt(hostTime)
                    let progress = CGFloat(max(0, min(1, currentTime / duration)))
                    ZStack(alignment: .topLeading) {
                        WaveformBars(peaks: peaks, gradient: nil)
                            .padding(.vertical, 5)
                            .allowsHitTesting(false)
                        WaveformBars(peaks: peaks, gradient: Theme.waveGradient)
                            .padding(.vertical, 5)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: progress * w)
                            }
                            .allowsHitTesting(false)
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2, height: h - 10)
                            .shadow(color: Theme.violet.opacity(0.95), radius: 6, x: 0, y: 0)
                            .offset(x: max(0, min(w - 2, progress * w - 1)), y: 5)
                            .allowsHitTesting(false)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let p = max(0, min(1, value.location.x / w))
                        onSeek(Double(p) * duration)
                    }
            )
        }
    }

    /// Estimates the monotonic host time at which the frame being prepared will be displayed.
    private func displayHostTime(for timeline: TimelineViewDefaultContext) -> Double {
        let now = CACurrentMediaTime()
        let untilDisplay = timeline.date.timeIntervalSinceReferenceDate - Date().timeIntervalSinceReferenceDate
        return now + max(0, min(0.05, untilDisplay))
    }
}

/// One layer of the waveform. Passing `gradient: nil` draws the dim unplayed bars; a gradient draws the
/// played bars (which are revealed with a mask as playback advances).
private struct WaveformBars: View {
    let peaks: [Float]
    let gradient: Gradient?

    var body: some View {
        Canvas { context, size in
            guard !peaks.isEmpty else { return }
            let barW: CGFloat = 2.0
            let stride: CGFloat = 3.3
            let barCount = min(peaks.count, Int(size.width / stride))
            guard barCount > 0 else { return }
            let totalW = CGFloat(barCount - 1) * stride + barW
            let startX = (size.width - totalW) / 2
            let midY = size.height / 2
            let gradientStart = CGPoint(x: 0, y: 0)
            let gradientEnd = CGPoint(x: size.width, y: 0)
            for i in 0..<barCount {
                let p = CGFloat(peaks[min(peaks.count - 1, i * peaks.count / barCount)])
                let amp = max(2.5, sqrt(max(0, p)) * (size.height - 12))
                let x = startX + CGFloat(i) * stride
                let rect = CGRect(x: x, y: midY - amp / 2, width: barW, height: amp)
                let path = Path(roundedRect: rect, cornerRadius: 1)
                if let gradient {
                    context.fill(path, with: .linearGradient(gradient, startPoint: gradientStart, endPoint: gradientEnd))
                } else {
                    context.fill(path, with: .color(Color.white.opacity(0.17)))
                }
            }
        }
    }
}
