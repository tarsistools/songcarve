import SwiftUI
import SongcarveCore

struct SongDetailView: View {
    @EnvironmentObject var model: AppModel
    let song: Song

    var body: some View {
        VStack(spacing: 12) {
            SongHeader(song: song)
            if let analysis = song.analysis {
                toolbar(analysis: analysis)
                content
                LyricsPanel(song: song)
                TransportBar(song: song)
            } else {
                AnalyzingView(song: song, job: model.jobs[song.id])
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Toolbar

    private func toolbar(analysis: Analysis) -> some View {
        HStack(spacing: 8) {
            ViewModeSwitcher()
            Spacer(minLength: 6)
            if model.viewMode == .grid {
                ChipButton(icon: "pencil", title: T("Editar acordes"),
                           active: model.editMode,
                           help: T("Modo edición: haz clic en un tiempo de la cuadrícula para cambiar su acorde")) {
                    model.editMode.toggle()
                }
                if !song.overrides.isEmpty {
                    ChipButton(icon: "arrow.uturn.backward",
                               title: T("Deshacer (\(song.overrides.count))"),
                               help: T("Quitar todas las correcciones manuales de acordes")) {
                        model.resetAllOverrides()
                    }
                }
            }
            StemsToolbarControl(song: song)
            ChipButton(icon: "metronome.fill", title: T("Conteo"),
                       active: model.countInEnabled,
                       help: T("Suena un compás de clics antes de empezar (solo al iniciar o tras saltar)")) {
                model.countInEnabled.toggle()
            }
            ChipButton(icon: "wand.and.stars", title: T("Simplificar"),
                       active: song.simplify,
                       help: T("Muestra solo acordes mayores y menores, sin séptimas ni suspensiones")) {
                model.toggleSimplify()
            }
        }
    }

    // MARK: Content

    private var content: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.panel.opacity(0.6))
            switch model.viewMode {
            case .grid:
                ChordGridView(song: song)
            case .diagrams:
                DiagramsView(song: song)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .decoFrame(corner: 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Header

struct SongHeader: View {
    @EnvironmentObject var model: AppModel
    let song: Song

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ArtworkView(song: song, store: model.store, size: 84, corner: 16)
                .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 8)
            VStack(alignment: .leading, spacing: 5) {
                Text(song.title)
                    .font(.decoDisplay(31))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(song.displayArtist)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                badges
                    .padding(.top, 2)
            }
            Spacer(minLength: 8)
            actions
        }
    }

    @ViewBuilder private var badges: some View {
        HStack(spacing: 6) {
            if let a = song.analysis {
                InfoPill(icon: "music.quarternote.3", text: TF("Clave: %@", song.keyDisplayName), tint: Theme.violet)
                InfoPill(icon: "metronome.fill", text: String(format: "%.0f BPM", a.bpm), tint: Theme.cyan)
                InfoPill(icon: "clock.fill", text: formatTime(song.duration), tint: Theme.pink)
                InfoPill(icon: "square.grid.3x2.fill", text: TF("%d compases", a.barCount), tint: Theme.amber)
            } else {
                InfoPill(icon: "clock.fill", text: formatTime(song.duration), tint: Theme.cyan)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            IconButton(systemName: song.isFavorite ? "star.fill" : "star",
                       help: song.isFavorite ? T("Quitar de favoritas") : T("Marcar como favorita"),
                       size: 36,
                       tint: song.isFavorite ? Theme.amber : nil) {
                model.toggleFavorite(song.id)
            }
            IconButton(systemName: "arrow.triangle.2.circlepath",
                       help: T("Volver a analizar la canción"),
                       size: 36) {
                model.reanalyze(song.id)
            }
            Menu {
                Button { model.exportPDF() } label: { Label(T("Exportar hoja de acordes (PDF)…"), systemImage: "doc.richtext") }
                Button { model.exportMIDI() } label: { Label(T("Exportar acordes (MIDI)…"), systemImage: "music.note.list") }
                Button { model.copyProgression() } label: { Label(T("Copiar progresión"), systemImage: "doc.on.doc") }
                Divider()
                Button { model.revealInFinder(song) } label: { Label(T("Revelar audio en Finder"), systemImage: "folder") }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.border, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(T("Exportar y compartir"))
        }
    }
}

// MARK: - View mode switcher

struct ViewModeSwitcher: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 3) {
            ForEach(ViewMode.allCases) { mode in
                Button {
                    model.viewMode = mode
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 11, weight: .bold))
                        Text(T(mode.title))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(model.viewMode == mode ? Color.white : Theme.textDim)
                    .padding(.horizontal, 13)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(model.viewMode == mode ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }
}

// MARK: - Analyzing state

struct AnalyzingView: View {
    let song: Song
    let job: AnalysisJob?

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 10)
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.07), lineWidth: 8)
                    .frame(width: 96, height: 96)
                Circle()
                    .trim(from: 0, to: max(0.03, job?.fraction ?? 0.03))
                    .stroke(Theme.violet, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 96, height: 96)
                    .animation(.easeOut(duration: 0.25), value: job?.fraction ?? 0)
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.violet)
            }
            Text(TF("Analizando «%@»", song.title))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .padding(.horizontal, 30)
            Text(job?.stage ?? "En cola…")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textDim)
            ProgressView(value: job?.fraction ?? 0)
                .progressViewStyle(.linear)
                .tint(Theme.violet)
                .frame(width: 320)
            Text(T("Detectando pulso, tonalidad y acordes directamente en tu Mac. Suele tardar unos segundos."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textFaint)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
