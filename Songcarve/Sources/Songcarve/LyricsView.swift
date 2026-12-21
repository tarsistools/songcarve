import SwiftUI
import SongcarveCore

// MARK: - Lyrics panel (bottom of the song view)

/// Compact synchronized-lyrics panel shown below the chords/diagrams and above the transport bar.
struct LyricsPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    @State private var expanded = false
    @State private var showEditor = false

    private var lyrics: Lyrics? { song.lyrics }
    private var status: LyricsLoadStatus? { model.lyricsLoadStatus(for: song.id) }

    private var synced: Bool { lyrics?.isSynced ?? false }
    private var activeIndex: Int? {
        guard let lyrics, lyrics.isSynced else { return nil }
        return lyrics.lineIndex(at: player.playheadTime())
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border).frame(height: 1)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.panel.opacity(0.9))
        )
        .decoFrame(corner: 16)
        .frame(height: expanded ? 248 : 122)
        .animation(.easeInOut(duration: 0.22), value: expanded)
        .sheet(isPresented: $showEditor) {
            LyricsEditorView(song: song)
                .environmentObject(model)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            SectionLabel(text: synced ? T("Letra sincronizada") : T("Letra"))
            if case .some(.loading) = status {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
            } else if synced {
                Text(T("Sincronizada"))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                    .overlay(Capsule().stroke(Theme.cyan.opacity(0.32), lineWidth: 1))
            } else if let lyrics, lyrics.hasText {
                Text(T("Sin tiempos"))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.amber.opacity(0.95))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Theme.amber.opacity(0.10)))
                    .overlay(Capsule().stroke(Theme.amber.opacity(0.28), lineWidth: 1))
                    .help(T("Pega la letra con tiempos LRC desde el lápiz para sincronizarla"))
            }
            if let source = lyrics?.source, !source.isEmpty {
                Text(source)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            IconButton(systemName: "arrow.clockwise",
                       help: T("Buscar letra de nuevo en LRCLIB"),
                       size: 25) {
                model.refreshLyrics(for: song.id)
            }
            IconButton(systemName: "pencil", help: T("Editar letra"), size: 25) {
                showEditor = true
            }
            IconButton(systemName: expanded ? "chevron.down" : "chevron.up",
                       help: expanded ? T("Contraer letra") : T("Expandir letra"),
                       size: 25) {
                expanded.toggle()
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 29)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if let lyrics, lyrics.hasText {
            lyricsList(lyrics)
        } else if let lyrics, lyrics.instrumental {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.brassBright.opacity(0.85))
                Text(T("Canción instrumental (sin letra)"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textDim)
            }
        } else {
            emptyContent
        }
    }

    private func lyricsList(_ lyrics: Lyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { idx, line in
                        lyricRow(line: line, index: idx, lyrics: lyrics)
                            .id(idx)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .onAppear {
                scroll(proxy, to: activeIndex ?? lyrics.firstSyncedIndex ?? 0, animated: false)
            }
            .onChange(of: activeIndex) { _, newValue in
                guard lyrics.isSynced, let newValue else { return }
                scroll(proxy, to: newValue, animated: true)
            }
        }
    }

    private func lyricRow(line: LyricLine, index: Int, lyrics: Lyrics) -> some View {
        let active = activeIndex == index
        let past: Bool = {
            guard let current = activeIndex else { return false }
            return index < current
        }()
        let time: Double? = line.time.map { max(0, $0 + lyrics.offset) }
        let canSeek = lyrics.isSynced && time != nil
        return Button {
            guard canSeek, let time else { return }
            model.seek(to: time)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if lyrics.isSynced, let time {
                    Text(formatTime(time))
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(active ? Theme.brassBright : Theme.textFaint.opacity(0.7))
                        .frame(width: 34, alignment: .trailing)
                }
                Text(line.text)
                    .font(.system(size: active ? 16 : 13.5, weight: active ? .bold : .medium, design: .rounded))
                    .foregroundStyle(lineColor(active: active, past: past))
                    .lineLimit(expanded ? 3 : 2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, active ? 5 : 3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? AnyShapeStyle(Theme.accentSoft) : AnyShapeStyle(Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(active ? Theme.brass.opacity(0.48) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canSeek)
        .help(canSeek ? T("Ir a este momento de la canción") : "")
        .animation(.easeOut(duration: 0.12), value: active)
    }

    private func lineColor(active: Bool, past: Bool) -> Color {
        if active { return Theme.paper }
        if past { return Theme.textFaint.opacity(0.72) }
        return Theme.text.opacity(0.82)
    }

    private func scroll(_ proxy: ScrollViewProxy, to index: Int, animated: Bool) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeInOut(duration: 0.45)) {
                    proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.34))
                }
            } else {
                proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.34))
            }
        }
    }

    private var emptyContent: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.quote")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.brassBright.opacity(0.7))
            VStack(alignment: .leading, spacing: 2) {
                switch status {
                case .some(.loading):
                    Text(T("Buscando letra sincronizada…"))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textDim)
                case .some(.notFound):
                    Text(T("No se encontró la letra de esta canción."))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textDim)
                case .some(.failed(let message)):
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.red.opacity(0.95))
                        .lineLimit(1)
                        .help(message)
                case .none:
                    Text(T("Sin letra todavía"))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textDim)
                    Text(T("Busca la letra sincronizada o pégala tú mismo."))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textFaint)
                }
            }
            Spacer(minLength: 6)
            Button {
                model.refreshLyrics(for: song.id)
            } label: {
                Text(T("Buscar letra"))
            }
            .buttonStyle(SecondaryButtonStyle(height: 28, corner: 8))
            Button {
                showEditor = true
            } label: {
                Text(T("Añadir letra"))
            }
            .buttonStyle(SecondaryButtonStyle(height: 28, corner: 8))
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Lyrics editor sheet

struct LyricsEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let song: Song

    @State private var text: String = ""
    @State private var offset: Double = 0
    @State private var didLoad = false
    @State private var validationError: String?

    private var parsedPreview: Lyrics {
        Lyrics.parse(text, source: "manual")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Editar letra"))
                        .font(.decoDisplay(22))
                        .foregroundStyle(Theme.text)
                    Text(song.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                }
                Spacer()
                if parsedPreview.isSynced {
                    InfoPill(icon: "checkmark.circle.fill", text: T("Sincronizada"), tint: Theme.cyan)
                } else {
                    InfoPill(icon: "clock", text: T("Sin tiempos"), tint: Theme.amber)
                }
            }

            Text(T("Pega la letra en formato LRC ([mm:ss.xx] texto) para sincronizarla, o texto normal para mostrarla sin tiempos."))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)

            TextEditor(text: $text)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
                .frame(minHeight: 310)

            if parsedPreview.isSynced {
                HStack(spacing: 8) {
                    Text(T("Desfase"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                    Button {
                        offset = max(-30, offset - 0.25)
                    } label: {
                        Text("−0.25 s")
                    }
                    .buttonStyle(SecondaryButtonStyle(height: 26, corner: 7))
                    Text(String(format: "%+.2f s", offset))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(abs(offset) > 0.001 ? Theme.cyan : Theme.text)
                        .frame(width: 64)
                    Button {
                        offset = min(30, offset + 0.25)
                    } label: {
                        Text("+0.25 s")
                    }
                    .buttonStyle(SecondaryButtonStyle(height: 26, corner: 7))
                    Button {
                        offset = 0
                    } label: {
                        Text(T("Restablecer"))
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.cyan)
                    .disabled(abs(offset) < 0.001)
                    .opacity(abs(offset) < 0.001 ? 0.45 : 1)
                    Spacer()
                    Text(T("Positivo = la letra aparece más tarde"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textFaint)
                }
            }

            if let validationError {
                Text(validationError)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.red)
            }

            HStack(spacing: 10) {
                if song.lyrics != nil {
                    Button {
                        model.setLyrics(nil)
                        dismiss()
                    } label: {
                        Text(T("Quitar letra"))
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(Theme.red.opacity(0.95))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text(T("Cancelar"))
                }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
                Button {
                    save()
                } label: {
                    Text(T("Guardar"))
                }
                .buttonStyle(PrimaryButtonStyle(height: 36, corner: 10))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 660, height: 540)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            text = song.lyrics?.editableText ?? ""
            offset = song.lyrics?.offset ?? 0
        }
    }

    private func save() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            model.setLyrics(nil)
            dismiss()
            return
        }
        var parsed = Lyrics.parse(text, source: "manual")
        guard parsed.hasText else {
            validationError = T("La letra está vacía.")
            return
        }
        parsed.offset = offset
        model.setLyrics(parsed)
        dismiss()
    }
}
