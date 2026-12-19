import SwiftUI
import SongcarveCore

/// Popover to correct the chord of a beat (or the whole bar).
struct ChordEditorView: View {
    @EnvironmentObject var model: AppModel
    let song: Song
    let beat: Int
    let onClose: () -> Void

    @State private var selectedRoot: Int?
    @State private var selectedQuality: ChordQuality
    @State private var isNone: Bool

    init(song: Song, beat: Int, onClose: @escaping () -> Void) {
        self.song = song
        self.beat = beat
        self.onClose = onClose
        let current = song.displayChord(at: beat)
        _selectedRoot = State(initialValue: current.root)
        _selectedQuality = State(initialValue: current.root == nil ? .major : current.quality)
        _isNone = State(initialValue: current.root == nil)
    }

    private var flats: Bool { song.preferFlatsDisplay }
    private var rootNames: [String] { flats ? ChordSymbol.flatNames : ChordSymbol.sharpNames }
    private var beatsPerBar: Int { max(1, song.beatsPerBar) }
    private var bar: Int { beat / beatsPerBar }
    private var beatInBar: Int { beat % beatsPerBar }
    private var isEdited: Bool { song.overrides[beat] != nil }

    private var pending: ChordSymbol {
        if isNone { return .none }
        return ChordSymbol(root: selectedRoot ?? 0, quality: selectedQuality)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            preview
            rootGrid
            qualityGrid
            footer
        }
        .padding(16)
        .frame(width: 352)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Editar acorde"))
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(TF("Compás %d · tiempo %d de %d", bar + 1, beatInBar + 1, beatsPerBar))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textDim)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: Preview

    private var preview: some View {
        HStack(spacing: 12) {
            Text(pending.name(preferFlats: flats))
                .font(.decoDisplay(38))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(minWidth: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(isNone ? T("Sin acorde") : "\(pending.quality.spanishName)\(isNone ? "" : " · \(pending.formulaText)")")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if isEdited {
                        InfoPill(icon: "pencil", text: T("Corregido"), tint: Theme.cyan)
                    }
                    if pending != song.soundingChord(at: beat).transposed(by: song.transpose - song.capo).simplifiedIfNeeded(song.simplify) {
                        InfoPill(icon: "sparkles", text: T("Cambio sin aplicar"), tint: Theme.amber)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Theme.border, lineWidth: 1)
        )
    }

    // MARK: Root picker

    private var rootGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: T("Nota fundamental"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 6), spacing: 5) {
                ForEach(0..<12, id: \.self) { pc in
                    let selected = !isNone && selectedRoot == pc
                    Button {
                        selectedRoot = pc
                        isNone = false
                    } label: {
                        Text(rootNames[pc])
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(selected ? Color.white : Theme.text.opacity(0.88))
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.055)))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(selected ? Color.clear : Theme.border, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Quality picker

    private var qualityGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: T("Tipo de acorde"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                ForEach(ChordQuality.pickerOrder, id: \.self) { q in
                    let selected = !isNone && selectedQuality == q
                    Button {
                        selectedQuality = q
                        isNone = false
                    } label: {
                        VStack(spacing: 1) {
                            Text(q.rawValue.isEmpty ? "Maj" : q.rawValue)
                                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(selected ? Color.white : Theme.text.opacity(0.92))
                            Text(q.spanishName)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(selected ? Color.white.opacity(0.85) : Theme.textFaint)
                        }
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.055)))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(selected ? Color.clear : Theme.border, lineWidth: 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                isNone = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isNone ? "checkmark.circle.fill" : "circle.slash")
                        .font(.system(size: 11, weight: .bold))
                    Text(T("Sin acorde (N.C.) · silencio o solo percusión"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(isNone ? Color.white : Theme.textDim)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isNone ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.045)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isNone ? Color.clear : Theme.border, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Footer actions

    private var footer: some View {
        HStack(spacing: 6) {
            if isEdited {
                Button(T("Restablecer")) {
                    model.resetOverride(beat: beat)
                    onClose()
                }
                .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                .help(T("Volver al acorde detectado automáticamente"))
            }
            Spacer(minLength: 0)
            Button(T("Aplicar al compás")) {
                let start = bar * beatsPerBar
                let all = Array(start..<min(song.beatCount, start + beatsPerBar))
                model.applyChord(pending, toBeats: all)
                onClose()
            }
            .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
            .help(T("Asigna este acorde a todos los tiempos del compás"))
            Button(T("Aplicar")) {
                model.applyChord(pending, toBeats: [beat])
                onClose()
            }
            .buttonStyle(PrimaryButtonStyle(height: 32, corner: 9))
            .keyboardShortcut(.defaultAction)
        }
    }
}

private extension ChordSymbol {
    func simplifiedIfNeeded(_ simplify: Bool) -> ChordSymbol {
        simplify ? simplified() : self
    }
}
