import SwiftUI
import SongcarveCore

// MARK: - Toolbar control: separate / progress / manage stems

struct StemsToolbarControl: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    var body: some View {
        if let job = model.stemJobs[song.id] {
            Button {
                model.cancelStemSeparation(song.id)
            } label: {
                HStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.18), lineWidth: 2.5).frame(width: 14, height: 14)
                        Circle().trim(from: 0, to: max(0.04, min(1, job.fraction)))
                            .stroke(Theme.brassBright, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 14, height: 14)
                    }
                    Text(job.queued ? L10n.t("En cola…") : L10n.t("Separando… %d%%", Int((job.fraction * 100).rounded())))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .heavy))
                        .opacity(0.7)
                }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.brass.opacity(0.16)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.brass.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(L10n.t("%@ · pulsa para cancelar", job.stage))
        } else if song.stems != nil {
            Menu {
                Button {
                    player.resetStemMix()
                } label: {
                    Label(L10n.t("Restablecer mezcla de pistas"), systemImage: "arrow.counterclockwise")
                }
                Divider()
                Button(role: .destructive) {
                    model.removeStems(song.id)
                } label: {
                    Label(L10n.t("Eliminar pistas separadas"), systemImage: "trash")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.brassBright)
                    Text(L10n.t("Pistas IA"))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .heavy))
                        .opacity(0.6)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.brass.opacity(0.35), lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.t("Voces, batería, bajo y otros separados con IA. Usa el mezclador bajo la onda para silenciar, aislar o ajustar cada pista."))
        } else {
            Button {
                model.startStemSeparation(song.id)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "waveform.badge.plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.brassBright)
                    Text(L10n.t("Separar pistas (IA)"))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.brass.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.brass.opacity(0.45), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(L10n.t("Separa la canción en voces, batería, bajo y otros con IA en tu Mac (Spleeter). Después podrás silenciar o aislar cada instrumento. En este Mac puede tardar un par de minutos por canción."))
        }
    }
}

// MARK: - Stem mixer bar (inside the transport bar)

struct StemsMixerBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine

    private var isModified: Bool {
        !player.stemMuted.isEmpty || !player.stemSolo.isEmpty || Stem.allCases.contains { abs((player.stemVolumes[$0] ?? 1) - 1) > 0.001 }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.t("PISTAS IA"))
                    .font(.decoLabel(9, weight: .bold))
                    .tracking(1.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.brassBright)
                Text(L10n.t("Mezclador"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(Theme.textFaint)
            }
            .frame(width: 66, alignment: .leading)

            ForEach(Stem.allCases) { stem in
                StemStrip(stem: stem)
            }
            Spacer(minLength: 0)
            IconButton(systemName: "arrow.counterclockwise",
                       help: L10n.t("Restablecer mezcla de pistas (volúmenes, silencios y solos)"),
                       size: 28) {
                player.resetStemMix()
            }
            .opacity(isModified ? 1.0 : 0.35)
            .disabled(!isModified)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.brass.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.brass.opacity(0.22), lineWidth: 1)
        )
    }
}

struct StemStrip: View {
    @EnvironmentObject var player: PlayerEngine
    let stem: Stem

    private var muted: Bool { player.stemMuted.contains(stem) }
    private var solo: Bool { player.stemSolo.contains(stem) }
    private var gain: Double { player.stemGain(for: stem) }
    private var audible: Bool { gain > 0.001 }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: stem.icon)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(audible ? Theme.brassBright : Theme.textFaint)
                    .frame(width: 14)
                Text(L10n.t(stem.titleKey))
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(audible ? Theme.text : Theme.textFaint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                Button {
                    player.toggleStemMute(stem)
                } label: {
                    Text(T("M"))
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(muted ? Color.white : Theme.textDim)
                        .frame(width: 18, height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(muted ? AnyShapeStyle(Theme.red.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(0.07)))
                        )
                }
                .buttonStyle(.plain)
                .help(muted ? L10n.t("Volver a escuchar: %@", L10n.t(stem.titleKey)) : L10n.t("Silenciar: %@", L10n.t(stem.titleKey)))
                Button {
                    player.toggleStemSolo(stem)
                } label: {
                    Text(T("S"))
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(solo ? Theme.ink : Theme.textDim)
                        .frame(width: 18, height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(solo ? AnyShapeStyle(Theme.brassBright) : AnyShapeStyle(Color.white.opacity(0.07)))
                        )
                }
                .buttonStyle(.plain)
                .help(solo ? L10n.t("Quitar solo: %@", L10n.t(stem.titleKey)) : L10n.t("Solo: escuchar únicamente %@", L10n.t(stem.titleKey)))
            }
            Slider(value: Binding(get: { player.stemVolumes[stem] ?? 1.0 }, set: { player.setStemVolume(stem, $0) }), in: 0...1)
                .controlSize(.mini)
                .tint(Theme.brassBright)
                .frame(height: 12)
                .help(L10n.t("Volumen de %@", L10n.t(stem.titleKey)))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: 150)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(audible ? Color.white.opacity(0.055) : Color.white.opacity(0.02))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(solo ? Theme.brassBright.opacity(0.8) : (muted ? Theme.red.opacity(0.5) : Theme.border), lineWidth: 1)
        )
        .opacity(audible ? 1.0 : 0.72)
    }
}
