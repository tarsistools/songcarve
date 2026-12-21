import SwiftUI
import SongcarveCore

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @State private var collectionEditor: CollectionEditorMode?
    @State private var collectionToDelete: SongCollection?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            addRow
                .padding(.horizontal, 14)
                .padding(.top, 18)
            discoverRow
                .padding(.horizontal, 14)
                .padding(.top, 8)
            searchField
                .padding(.horizontal, 14)
                .padding(.top, 12)
            filterRow
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
            collectionsSection
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            Rectangle().fill(Theme.border).frame(height: 1)
            songList
            footer
        }
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.border).frame(width: 1)
        }
        .sheet(item: $collectionEditor) { mode in
            CollectionEditorSheet(mode: mode)
                .environmentObject(model)
        }
        .alert(T("Eliminar colección"), isPresented: Binding(
            get: { collectionToDelete != nil },
            set: { if !$0 { collectionToDelete = nil } }
        )) {
            Button(T("Eliminar"), role: .destructive) {
                if let collection = collectionToDelete {
                    model.deleteCollection(collection.id)
                }
                collectionToDelete = nil
            }
            Button(T("Cancelar"), role: .cancel) { collectionToDelete = nil }
        } message: {
            if let collection = collectionToDelete {
                Text(TF("¿Eliminar «%@»? Las canciones seguirán en tu biblioteca.", collection.name))
            }
        }
    }

    // MARK: Collections (folders & playlists)

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                SectionLabel(text: T("Carpetas y listas"))
                Spacer(minLength: 2)
                Button {
                    collectionEditor = .create(.folder)
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Theme.amber)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .help(T("Nueva carpeta"))
                Button {
                    collectionEditor = .create(.playlist)
                } label: {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Theme.cyan)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .help(T("Nueva lista de reproducción"))
            }
            if model.collections.isEmpty {
                Text(T("Crea carpetas o listas para organizar tus canciones."))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.collections) { collection in
                            CollectionSidebarRow(collection: collection,
                                                 selected: model.selectedCollectionID == collection.id,
                                                 onRename: { collectionEditor = .rename(collection) },
                                                 onDelete: { collectionToDelete = collection })
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxHeight: min(CGFloat(model.collections.count) * 28 + 4, 132))
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            RoundelEmblem(size: 46)
                .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text("SONGCARVE")
                    .font(.decoLabel(19, weight: .bold))
                    .tracking(2.2)
                    .foregroundStyle(Theme.text)
                Text("by Tarsis Tools")
                    .font(.decoLabel(8.5, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(Theme.brassBright)
                Text(T("acordes para cualquier canción"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .padding(.top, 1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 44)
    }

    // MARK: Add buttons

    private var addRow: some View {
        HStack(spacing: 8) {
            Button {
                model.showFileImporter = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .heavy))
                    Text(T("Añadir archivos"))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(height: 42))
            .help(T("Añadir canciones desde tu Mac (MP3, M4A, WAV, FLAC, AIFF…)"))
            .keyboardShortcut("o", modifiers: .command)

            IconButton(systemName: "link", help: T("Importar desde enlace (YouTube, SoundCloud…)"), size: 42, corner: 12) {
                model.openLinkSheet()
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
        }
    }

    // MARK: Discover (online search + Suno)

    private var discoverRow: some View {
        HStack(spacing: 8) {
            Button {
                model.openSearchSheet()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(T("Buscar canciones"))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(height: 36, corner: 11))
            .help(T("Buscar canciones online en YouTube / SoundCloud y añadirlas (⇧⌘F)"))

            Button {
                model.openSunoSheet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0xFDE68A))
                    Text(T("Suno"))
                }
            }
            .buttonStyle(SecondaryButtonStyle(height: 36, corner: 11))
            .help(T("Conectar tu cuenta de Suno y traer tus canciones"))
        }
    }

    // MARK: Search

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textFaint)
            TextField(T("Buscar canciones o artistas"), text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.text)
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textFaint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.panelHi.opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
    }

    // MARK: Filters

    private var filterRow: some View {
        HStack(spacing: 6) {
            filterChip(.all, title: T("Todas"), count: model.songs.count)
            filterChip(.favorites, title: T("Favoritas"), count: model.favoriteCount)
            Spacer(minLength: 0)
            if model.isPreparingImport {
                ProgressView().controlSize(.small).scaleEffect(0.7)
            }
        }
    }

    private func filterChip(_ f: LibraryFilter, title: String, count: Int) -> some View {
        let selected = model.filter == f && model.selectedCollectionID == nil
        return Button {
            model.selectedCollectionID = nil
            model.filter = f
        } label: {
            Text("\(T(title)) \(count)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? Color.white : Theme.textDim)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    Capsule().fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.045)))
                )
                .overlay(Capsule().stroke(selected ? Color.clear : Theme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: Song list

    private var songList: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                if model.songs.isEmpty {
                    emptyHint(icon: "music.note.list",
                              title: T("Tu biblioteca está vacía"),
                              subtitle: T("Añade archivos de audio o pega un enlace para empezar."))
                } else if model.filteredSongs.isEmpty {
                    if let collection = model.selectedCollection {
                        emptyHint(icon: collection.kind.icon,
                                  title: T("Colección vacía"),
                                  subtitle: T("Usa el menú contextual de una canción → «Añadir a carpeta o lista» para añadirla aquí."))
                    } else {
                        emptyHint(icon: "magnifyingglass",
                                  title: T("Sin resultados"),
                                  subtitle: model.filter == .favorites ? T("Marca canciones con ★ para verlas aquí.") : T("Prueba con otro título o artista."))
                    }
                } else {
                    ForEach(model.filteredSongs) { song in
                        SongRow(song: song, isSelected: song.id == model.selectedSongID)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 9)
        }
        .frame(maxHeight: .infinity)
    }

    private func emptyHint(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.textFaint)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textDim)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textFaint)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 44)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(height: 1)
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.songs.count == 1 ? TF("%d canción · sin límites", 1) : TF("%d canciones · sin límites", model.songs.count))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Button {
                        model.revealLibraryInFinder()
                    } label: {
                        Text(T("Abrir biblioteca en Finder"))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textFaint)
                    }
                    .buttonStyle(.plain)
                    Text("© 2026 Tarsis Tools · v\(AppConfig.version)")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.textFaint.opacity(0.8))
                }
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.ytDlpAvailable ? Theme.green : Theme.textFaint)
                        .frame(width: 6, height: 6)
                    Text(model.ytDlpAvailable ? "yt-dlp ✓" : "yt-dlp —")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                }
                .help(model.ytDlpAvailable
                      ? T("Importación desde YouTube, SoundCloud y más disponible")
                      : T("Instala yt-dlp (brew install yt-dlp) para importar desde enlaces"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }
}

// MARK: - Song row

struct SongRow: View {
    @EnvironmentObject var model: AppModel
    let song: Song
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(song: song, store: model.store, size: 44, corner: 10)
                .overlay(alignment: .topTrailing) {
                    if song.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(Theme.amber)
                            .padding(3)
                            .background(Circle().fill(Theme.bgDeep.opacity(0.9)))
                            .offset(x: 4, y: -4)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(song.displayArtist)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                if let job = model.jobs[song.id] {
                    HStack(spacing: 5) {
                        ProgressView(value: job.fraction)
                            .progressViewStyle(.linear)
                            .tint(Theme.violet)
                            .frame(width: 64)
                        Text(job.stage)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.textFaint)
                            .lineLimit(1)
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .hoverHighlight(corner: 12, selected: isSelected)
        .onTapGesture { model.selectSong(song.id) }
        .contextMenu { contextMenu }
    }

    @ViewBuilder private var trailing: some View {
        if let job = model.jobs[song.id] {
            AnalysisRing(fraction: job.fraction)
        } else if isSelected {
            NowPlayingBadge()
        } else if let a = song.analysis {
            let k = MusicalKey(root: a.keyRoot + song.transpose - song.capo, isMinor: a.keyIsMinor)
            let names = song.preferFlatsDisplay ? ChordSymbol.flatNames : ChordSymbol.sharpNames
            Text(names[k.root] + (k.isMinor ? "m" : ""))
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textDim)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .help(TF("Tonalidad: %@", song.keyDisplayName))
        }
    }

    @ViewBuilder private var contextMenu: some View {
        Button {
            model.selectSong(song.id)
        } label: { Label(T("Abrir"), systemImage: "music.note") }
        Button {
            model.toggleFavorite(song.id)
        } label: { Label(song.isFavorite ? T("Quitar de favoritas") : T("Marcar como favorita"), systemImage: song.isFavorite ? "star.slash" : "star") }
        Menu {
            if model.collections.isEmpty {
                Text(T("Crea una carpeta o lista primero"))
            }
            ForEach(model.collections) { collection in
                Button {
                    model.toggleSong(song.id, in: collection.id)
                } label: {
                    Label(collection.name, systemImage: collection.contains(song.id) ? "checkmark" : collection.kind.icon)
                }
            }
        } label: {
            Label(T("Añadir a carpeta o lista"), systemImage: "folder.badge.plus")
        }
        Button {
            model.reanalyze(song.id)
        } label: { Label(T("Re-analizar"), systemImage: "arrow.triangle.2.circlepath") }
        Button {
            model.revealInFinder(song)
        } label: { Label(T("Revelar en Finder"), systemImage: "folder") }
        Divider()
        Button(role: .destructive) {
            model.removeSong(song.id)
        } label: { Label(T("Eliminar canción"), systemImage: "trash") }
    }
}

// MARK: - Small widgets

struct AnalysisRing: View {
    let fraction: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.09), lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, fraction)))
                .stroke(Theme.violet, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((fraction * 100).rounded()))")
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textDim)
                .monospacedDigit()
        }
        .frame(width: 27, height: 27)
        .help(T("Analizando…"))
    }
}

struct NowPlayingBadge: View {
    @EnvironmentObject var player: PlayerEngine
    var body: some View {
        Group {
            if player.isPlaying {
                EqualizerBars(color: Theme.violet)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.violet)
                    .frame(width: 18, height: 18)
            }
        }
        .frame(width: 24, height: 24)
    }
}

struct EqualizerBars: View {
    var color: Color = Theme.violet
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 14.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: 3.5, height: barHeight(t: t, i: i))
                }
            }
            .frame(width: 18, height: 16, alignment: .bottom)
        }
    }

    private func barHeight(t: TimeInterval, i: Int) -> CGFloat {
        let speed = 5.5 + Double(i) * 1.9
        let value = abs(sin(t * speed + Double(i) * 1.3))
        return CGFloat(4.0 + 11.0 * value)
    }
}
