import SwiftUI
import AppKit
import SongcarveCore

// MARK: - Search state

@MainActor
final class SongSearchModel: ObservableObject {
    @Published var query = ""
    @Published var source: SearchSource = .youtube
    @Published var results: [SearchResult] = []
    @Published var isSearching = false
    @Published var error: String?
    @Published var lastQuery = ""
    @Published var imports: [String: ImportState] = [:]
    @Published var focusRequest = 0

    private var searchTask: Task<Void, Never>?
    private var token = UUID()

    var hasSearched: Bool { !lastQuery.isEmpty || isSearching || error != nil }

    func search(query explicit: String? = nil, source explicitSource: SearchSource? = nil) {
        if let explicit { query = explicit }
        if let explicitSource { source = explicitSource }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchTask?.cancel()
        let myToken = UUID()
        token = myToken
        lastQuery = q
        isSearching = true
        error = nil
        let src = source
        searchTask = Task { [weak self] in
            do {
                let res = try await SongSearch.search(query: q, source: src)
                guard !Task.isCancelled, let self, self.token == myToken else { return }
                self.results = res
                self.isSearching = false
                if res.isEmpty {
                    self.error = TF("No se encontraron canciones para «%@». Prueba con otras palabras: «artista canción» o solo el título.", q)
                }
            } catch {
                guard !Task.isCancelled, let self, self.token == myToken else { return }
                self.results = []
                self.isSearching = false
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func changeSource(_ newSource: SearchSource) {
        guard newSource != source else { return }
        source = newSource
        if hasSearched && !lastQuery.isEmpty {
            search(source: newSource)
        }
    }

    func clear() {
        searchTask?.cancel()
        query = ""
        lastQuery = ""
        results = []
        error = nil
        isSearching = false
    }
}

// MARK: - Search sheet

struct SearchSongsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var search: SongSearchModel
    @FocusState private var focused: Bool
    @State private var showChordify = false

    private let suggestions = ["Let It Be", "Knockin' on Heaven's Door", "Someone Like You", "Hotel California",
                               "Wonderwall", "Bohemian Rhapsody", "Imagine", "La Bamba", "Cielito Lindo",
                               "Despacito", "Perfect", "Hallelujah"]

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 13)
            searchControls
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            Rectangle().fill(Theme.border).frame(height: 1)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .frame(width: 740, height: 670)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { focused = true }
        }
        .onChange(of: search.focusRequest) { _, _ in
            focused = true
        }
        .sheet(isPresented: $showChordify) {
            ChordifyImportView()
                .environmentObject(model)
                .environmentObject(model.chordify)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 44, height: 44)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Buscar canciones"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("Encuentra la canción que quieres tocar, añádela y Songcarve le saca los acordes"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Search controls

    private var searchControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textFaint)
                    TextField(T("Canción, artista o «artista - canción»"), text: $search.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.text)
                        .focused($focused)
                        .onSubmit { search.search() }
                    if !search.query.isEmpty {
                        Button {
                            search.clear()
                            focused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textFaint)
                        }
                        .buttonStyle(.plain)
                        .help(T("Borrar búsqueda"))
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.panelHi.opacity(0.75)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))

                Button {
                    search.search()
                } label: {
                    HStack(spacing: 7) {
                        if search.isSearching {
                            ProgressView().controlSize(.small).scaleEffect(0.75)
                        } else {
                            Image(systemName: "magnifyingglass")
                        }
                        Text(T(search.isSearching ? "Buscando…" : "Buscar"))
                    }
                    .frame(minWidth: 88)
                }
                .buttonStyle(PrimaryButtonStyle(height: 42, corner: 11))
                .disabled(search.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || search.isSearching)
            }
            HStack(spacing: 6) {
                Text(T("Buscar en"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textFaint)
                ForEach(SearchSource.allCases) { src in
                    sourceChip(src)
                }
                Spacer(minLength: 4)
                Button {
                    showChordify = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(T("Chordify"))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    }
                }
                .buttonStyle(SecondaryButtonStyle(height: 26, corner: 8))
                .help(T("Importar canciones desde tu perfil de Chordify (experimental, con aviso de términos y fallback manual)"))
                if !model.ytDlpAvailable {
                    Label(T("yt-dlp no instalado"), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                }
            }
        }
    }

    private func sourceChip(_ src: SearchSource) -> some View {
        let selected = search.source == src
        return Button {
            search.changeSource(src)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: src.icon).font(.system(size: 10, weight: .bold))
                Text(src.title).font(.system(size: 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(selected ? Color.white : Theme.textDim)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.05)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? Color.clear : Theme.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(search.isSearching)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if search.isSearching && search.results.isEmpty {
            loadingState
        } else if let message = search.error, search.results.isEmpty {
            if !model.ytDlpAvailable {
                missingToolState
            } else {
                errorState(message)
            }
        } else if search.results.isEmpty {
            suggestionsState
        } else {
            resultsList
        }
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle().fill(Theme.accentSoft).frame(width: 74, height: 74)
                ProgressView().controlSize(.large).scaleEffect(1.1)
            }
            Text(TF("Buscando «%@» en %@…", search.lastQuery, search.source == .both ? T("YouTube y SoundCloud") : search.source.title))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            Text(T("Suele tardar unos segundos."))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.amber)
            Text(T("No se pudo completar la búsqueda"))
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(T("Reintentar")) { search.search() }
                    .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                Button(T("Probar con SoundCloud")) { search.changeSource(.soundcloud) }
                    .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                    .opacity(search.source == .soundcloud ? 0.5 : 1)
                    .disabled(search.source == .soundcloud)
            }
            Text(T("Consejo: escribe «artista canción» o solo el título, sin «official video» ni otros añadidos."))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .padding(.top, 2)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var missingToolState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "terminal.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.amber)
            Text(T("Falta yt-dlp para buscar online"))
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
            Text(T("Songcarve usa yt-dlp para consultar YouTube y SoundCloud. Instálalo con Homebrew y vuelve a abrir la app; mientras tanto puedes añadir tus propios archivos de audio."))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 470)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(T("brew install yt-dlp"))
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.35)))
                Button(T("Copiar")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("brew install yt-dlp", forType: .string)
                    model.showToast(T("Comando copiado"))
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.cyan)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var suggestionsState: some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(Theme.accentSoft).frame(width: 86, height: 86)
                    Image(systemName: "music.note.list")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Theme.text)
                }
                .padding(.top, 22)
                VStack(spacing: 6) {
                    Text(T("¿Qué quieres tocar hoy?"))
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text(T("Escribe el título o el artista y elige entre los resultados. La canción se descarga, se analiza y aparece en tu biblioteca con sus acordes."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 520)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: T("Prueba con"))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(suggestions, id: \.self) { suggestion in
                            Button {
                                focused = false
                                search.search(query: suggestion)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "music.note")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Theme.violet)
                                    Text(suggestion)
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Theme.text.opacity(0.9))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.border, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 620)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity)
        }
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(spacing: 5) {
                HStack(spacing: 8) {
                    Text(search.results.count == 1 ? TF("%d resultado para «%@»", 1, search.lastQuery) : TF("%d resultados para «%@»", search.results.count, search.lastQuery))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if search.isSearching {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text(T("Buscando…")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.textDim)
                        }
                    } else {
                        Text(TF("Ordenados por relevancia · %@", search.source == .both ? T("Ambas") : search.source.title))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.textFaint)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 3)

                ForEach(Array(search.results.enumerated()), id: \.element.id) { index, result in
                    SearchResultRow(result: result, index: index + 1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(height: 1)
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textFaint)
                Text(T("Las canciones se descargan con yt-dlp y se analizan en tu Mac. Añade solo música que tengas derecho a escuchar y aprender."))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button(T("¿Tienes un enlace? Pégalo aquí")) {
                    model.switchFromSearchToLink()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.cyan)
                .fixedSize()
                Button(T("Cerrar")) {
                    model.showSearchSheet = false
                }
                .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
        }
    }
}

// MARK: - Result row

struct SearchResultRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var search: SongSearchModel
    let result: SearchResult
    let index: Int

    @State private var hover = false

    private var state: ImportState? { search.imports[result.id] }
    private var inLibrary: Bool {
        model.existingSong(matchingTitle: result.title, artist: result.artist) != nil
    }

    var body: some View {
        HStack(spacing: 10) {
            Text("\(index)")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .monospacedDigit()
                .frame(width: 20, alignment: .trailing)
            RemoteThumbnail(url: result.thumbnailURL, width: 74, height: 46, corner: 8, iconSize: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(result.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    SourceBadge(source: result.source)
                    Text(result.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                    Text(T("·"))
                        .foregroundStyle(Theme.textFaint)
                    Text(formatTime(result.duration))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textFaint)
                        .monospacedDigit()
                    if inLibrary && state == nil {
                        Text(T("Ya en tu biblioteca"))
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.cyan)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                            .lineLimit(1)
                    }
                }
                if case .failed(let message) = state?.phase {
                    Text(message)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.red.opacity(0.95))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 6)
            trailingControl
                .frame(width: 128, alignment: .trailing)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hover ? 0.05 : 0.022))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
        .onHover { hover = $0 }
        .contextMenu {
            Button {
                model.importSearchResult(result)
            } label: { Label(T("Añadir a mi biblioteca"), systemImage: "plus.circle") }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.pageURL.absoluteString, forType: .string)
                model.showToast(T("Enlace copiado"))
            } label: { Label(T("Copiar enlace"), systemImage: "link") }
        }
    }

    @ViewBuilder private var trailingControl: some View {
        if let state {
            switch state.phase {
            case .working:
                VStack(alignment: .trailing, spacing: 4) {
                    Text(state.stage)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    HStack(spacing: 5) {
                        ProgressView(value: max(0.03, min(1, state.progress)))
                            .progressViewStyle(.linear)
                            .tint(Theme.violet)
                            .frame(width: 82)
                        Text("\(Int((state.progress * 100).rounded()))%")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.cyan)
                            .monospacedDigit()
                            .frame(width: 30, alignment: .trailing)
                    }
                }
            case .failed:
                Button {
                    model.importSearchResult(result)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text(T("Reintentar"))
                    }
                }
                .buttonStyle(SmallActionButtonStyle(kind: .neutral))
                .help(T("Volver a intentar la importación"))
            case .added:
                Button {
                    model.openAddedSong(state.songID)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(T("Abrir"))
                    }
                }
                .buttonStyle(SmallActionButtonStyle(kind: .success))
                .help(T("Ya está en tu biblioteca: abrir la canción"))
            }
        } else {
            Button {
                model.importSearchResult(result)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                    Text(T("Añadir"))
                }
            }
            .buttonStyle(SmallActionButtonStyle(kind: .accent))
            .help(T("Descargar, analizar y añadir a tu biblioteca"))
        }
    }
}

// MARK: - Shared small components

struct SmallActionButtonStyle: ButtonStyle {
    enum Kind { case accent, neutral, success, danger }
    var kind: Kind = .accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .bold, design: .rounded))
            .foregroundStyle(foreground)
            .padding(.horizontal, 11)
            .frame(minHeight: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(fill(pressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .accent, .success, .danger: return .white
        case .neutral: return Theme.text
        }
    }

    private func fill(pressed: Bool) -> AnyShapeStyle {
        switch kind {
        case .accent:
            return pressed ? AnyShapeStyle(Theme.accent.opacity(0.85)) : AnyShapeStyle(Theme.accent)
        case .neutral:
            return AnyShapeStyle(Color.white.opacity(pressed ? 0.04 : 0.08))
        case .success:
            return AnyShapeStyle(Theme.green.opacity(pressed ? 0.16 : 0.22))
        case .danger:
            return AnyShapeStyle(Theme.red.opacity(pressed ? 0.16 : 0.22))
        }
    }

    private var borderColor: Color {
        switch kind {
        case .accent: return Color.white.opacity(0.16)
        case .neutral: return Theme.border
        case .success: return Theme.green.opacity(0.55)
        case .danger: return Theme.red.opacity(0.5)
        }
    }
}

struct SourceBadge: View {
    let source: SearchSource

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: source == .soundcloud ? "cloud.fill" : "play.rectangle.fill")
                .font(.system(size: 8, weight: .bold))
            Text(source == .soundcloud ? "SoundCloud" : "YouTube")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().stroke(tint.opacity(0.3), lineWidth: 1))
        .fixedSize()
    }

    private var tint: Color {
        source == .soundcloud ? Color(hex: 0xFF8A3D) : Color(hex: 0xFF6B6B)
    }
}

/// Remote image with a themed placeholder (works in sheets and lists).
struct RemoteThumbnail: View {
    let url: URL?
    var width: CGFloat = 74
    var height: CGFloat = 46
    var corner: CGFloat = 8
    var iconSize: CGFloat = 16

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: .fill)
                    case .failure:
                        placeholder
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x33266B), Color(hex: 0x5B2A66)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note")
                .font(.system(size: iconSize, weight: .bold))
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}
