import SwiftUI
import SongcarveCore

/// Beat-synced chord grid: rows of bars, one cell per beat. Click a cell to seek, click the pencil/“Editar acordes” to change a chord.
struct ChordGridView: View {
    @EnvironmentObject var model: AppModel
    let song: Song

    @State private var activeBeat: Int = 0
    @State private var editorBeat: Int? = nil
    @State private var lastAutoRow: Int = -1
    @State private var didInitialScroll = false
    @State private var scrollRequest = GridScrollRequest()

    private var beatsPerBar: Int { max(1, song.beatsPerBar) }
    private let barsPerRow = GridLayout.barsPerRow
    private var barCount: Int { max(1, song.barCount) }
    private var rowCount: Int { max(1, Int(ceil(Double(barCount) / Double(barsPerRow)))) }
    private var rowSpan: Int { barsPerRow * beatsPerBar }
    private var flats: Bool { song.preferFlatsDisplay }

    var body: some View {
        let playerRef = model.player
        let currentSong = song
        let span = rowSpan
        let rows = rowCount
        let autoOffset: GridScrollDriver.OffsetProvider = { hostTime, viewportHeight in
            let time = playerRef.playheadTime(at: hostTime)
            return GridLayout.targetScrollOffset(song: currentSong, rowSpan: span, rowCount: rows,
                                                 time: time, viewportHeight: viewportHeight)
        }
        let playingProvider: GridScrollDriver.PlayingProvider = { playerRef.isPlaying }
        ScrollView {
            LazyVStack(spacing: GridLayout.rowSpacing) {
                ForEach(0..<rowCount, id: \.self) { row in
                    rowView(row: row)
                        .frame(height: GridLayout.rowHeight, alignment: .top)
                        .id(row)
                }
                Color.clear.frame(height: GridLayout.bottomPadding)
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topLeading) {
                GridPlayheadOverlay(player: playerRef, song: song, rowSpan: rowSpan, rowCount: rowCount)
            }
            .background(
                GridScrollDriver(request: scrollRequest, autoOffset: autoOffset, isPlayingProvider: playingProvider)
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
            )
            .background(
                GridBeatTracker(player: playerRef, song: song) { idx in
                    beatDidChange(idx)
                }
            )
            .padding(.horizontal, GridLayout.horizontalPadding)
            .padding(.top, GridLayout.topPadding)
        }
        .onAppear {
            syncInitial()
        }
        .onChange(of: song.id) { _, _ in
            editorBeat = nil
            activeBeat = 0
            lastAutoRow = -1
            didInitialScroll = false
            syncInitial()
        }
    }

    // MARK: Rows

    private func rowView(row: Int) -> some View {
        HStack(alignment: .top, spacing: GridLayout.cardGap) {
            ForEach(0..<barsPerRow, id: \.self) { col in
                let bar = row * barsPerRow + col
                if bar < barCount {
                    BarCard(song: song, bar: bar, activeBeat: activeBeat, looped: model.loopedBar == bar,
                            editMode: model.editMode, flats: flats,
                            onSeek: { beat in seek(to: beat) },
                            onEdit: { beat in editorBeat = beat },
                            editorBeat: $editorBeat)
                        .frame(maxWidth: .infinity)
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity, minHeight: 84)
                }
            }
        }
    }

    // MARK: Synchronisation

    private func syncInitial() {
        guard song.beatCount > 0 else { return }
        let idx = GridLayout.beatIndex(song: song, time: model.player.currentTime)
        activeBeat = idx
        lastAutoRow = idx / rowSpan
        didInitialScroll = true
        requestScroll(animated: false)
    }

    private func beatDidChange(_ idx: Int) {
        if idx != activeBeat { activeBeat = idx }
        let row = idx / rowSpan
        let rowChanged = row != lastAutoRow
        guard rowChanged || !didInitialScroll else { return }
        lastAutoRow = row
        didInitialScroll = true
        if rowChanged && !model.player.isPlaying {
            // Paused seek / bar step: glide to the new row. While playing, the driver follows continuously.
            requestScroll(animated: true)
        }
    }

    private func requestScroll(animated: Bool) {
        scrollRequest.id += 1
        scrollRequest.animated = animated
    }

    private func seek(to beat: Int) {
        editorBeat = nil
        let target = max(0, min(song.beatCount - 1, beat))
        model.seekToBeat(target)
        if activeBeat != target {
            activeBeat = target
        }
        lastAutoRow = target / rowSpan
        didInitialScroll = true
        requestScroll(animated: true)
    }
}

// MARK: - Bar

struct BarCard: View {
    @EnvironmentObject var model: AppModel
    let song: Song
    let bar: Int
    let activeBeat: Int
    let looped: Bool
    let editMode: Bool
    let flats: Bool
    let onSeek: (Int) -> Void
    let onEdit: (Int) -> Void
    @Binding var editorBeat: Int?

    @State private var hoverBar = false

    private var beatsPerBar: Int { max(1, song.beatsPerBar) }
    private var activeBar: Int { activeBeat / beatsPerBar }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Text("\(bar + 1)")
                    .font(.decoLabel(9.5, weight: .bold))
                    .foregroundStyle(looped ? Theme.cyan : Theme.textFaint)
                    .monospacedDigit()
                if looped {
                    Image(systemName: "repeat")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(Theme.cyan)
                    Text(T("Bucle"))
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.cyan)
                }
                Spacer(minLength: 0)
                Button {
                    model.toggleLoop(bar: bar)
                } label: {
                    Image(systemName: looped ? "repeat.circle.fill" : "repeat")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(looped ? Theme.cyan : Theme.textFaint)
                        .frame(width: 22, height: 19)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(looped || hoverBar ? 1.0 : 0.4)
                .help(looped ? T("Quitar la repetición de este compás") : T("Repetir solo este compás"))
            }
            .padding(.horizontal, 3)

            HStack(spacing: 3) {
                ForEach(0..<beatsPerBar, id: \.self) { b in
                    let beat = bar * beatsPerBar + b
                    if beat < song.beatCount {
                        BeatCellView(
                            song: song,
                            beat: beat,
                            isActive: activeBeat == beat,
                            inActiveBar: activeBar == bar,
                            editMode: editMode,
                            flats: flats,
                            editorBeat: $editorBeat,
                            onSeek: { onSeek(beat) },
                            onEdit: { onEdit(beat) }
                        )
                    } else {
                        Color.clear.frame(maxWidth: .infinity, minHeight: 54)
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 7)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.white.opacity(0.032))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
        .onHover { hoverBar = $0 }
    }

    private var borderColor: Color {
        if looped { return Theme.cyan.opacity(0.6) }
        if activeBar == bar { return Theme.violet.opacity(0.45) }
        return Theme.border
    }
}

// MARK: - Cell

struct BeatCellView: View {
    @EnvironmentObject var model: AppModel
    let song: Song
    let beat: Int
    let isActive: Bool
    let inActiveBar: Bool
    let editMode: Bool
    let flats: Bool
    @Binding var editorBeat: Int?
    let onSeek: () -> Void
    let onEdit: () -> Void

    @State private var hover = false

    private var chord: ChordSymbol { song.displayChord(at: beat, preferFlats: flats) }
    private var previousChord: ChordSymbol? { beat > 0 ? song.displayChord(at: beat - 1, preferFlats: flats) : nil }
    private var isChange: Bool { beat == 0 || previousChord != chord }
    private var isEdited: Bool { song.overrides[beat] != nil }
    private var name: String { chord.name(preferFlats: flats) }

    var body: some View {
        Button {
            if editMode { onEdit() } else { onSeek() }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(fillStyle)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(strokeStyle, lineWidth: isActive ? 1.5 : 1)
                Text(name)
                    .font(.system(size: fontSize + 2, weight: isActive || isChange ? .bold : .regular, design: .serif))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 3)
                if isEdited {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isActive ? Color.white : Theme.cyan)
                        .padding(4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                } else if hover && !isActive {
                    Image(systemName: editMode ? "pencil" : "hand.tap")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.text.opacity(0.65))
                        .padding(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(helpText)
        .popover(isPresented: Binding(get: { editorBeat == beat }, set: { if !$0 { editorBeat = nil } }), arrowEdge: .bottom) {
            ChordEditorView(song: song, beat: beat) {
                editorBeat = nil
            }
            .environmentObject(model)
        }
    }

    private var fontSize: CGFloat {
        let count = name.count
        if count <= 2 { return 20 }
        if count == 3 { return 18 }
        if count == 4 { return 16 }
        if count == 5 { return 14.5 }
        return 13
    }

    private var labelColor: Color {
        if isActive { return .white }
        if chord.isNone { return Theme.textFaint }
        if isChange { return Theme.text }
        return Theme.text.opacity(0.46)
    }

    private var fillStyle: AnyShapeStyle {
        if isActive { return AnyShapeStyle(Theme.accent) }
        if chord.isNone { return AnyShapeStyle(Color.white.opacity(0.028)) }
        if isChange { return AnyShapeStyle(Color.white.opacity(hover ? 0.085 : 0.062)) }
        return AnyShapeStyle(Color.white.opacity(hover ? 0.06 : 0.028))
    }

    private var strokeStyle: Color {
        if isActive { return Color.white.opacity(0.28) }
        return Theme.border
    }

    private var helpText: String {
        if editMode {
            return T("Cambiar el acorde de este tiempo")
        }
        return T("Ir a este tiempo · usa «Editar acordes» o pasa el cursor para cambiarlo")
    }
}
