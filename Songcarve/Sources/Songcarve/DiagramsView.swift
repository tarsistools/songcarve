import SwiftUI
import SongcarveCore

/// Animated chord diagrams view: big diagram of the sounding chord + next chord + clickable progression.
struct DiagramsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    @State private var activeBeat: Int = 0

    private var beatsPerBar: Int { max(1, song.beatsPerBar) }
    private var flats: Bool { song.preferFlatsDisplay }
    private var segments: [Song.DisplaySegment] { song.segments(preferFlats: flats) }

    /// Segment to display: the sounding chord, or the next real chord while in a silent/padding beat.
    private var currentSegment: Song.DisplaySegment? {
        let segs = segments
        guard !segs.isEmpty else { return nil }
        let index = segs.firstIndex { activeBeat >= $0.startBeat && activeBeat < $0.startBeat + $0.beatCount } ?? (segs.count - 1)
        let seg = segs[index]
        if seg.chord.isNone, let next = segs[index...].first(where: { !$0.chord.isNone }) {
            return next
        }
        return seg
    }

    private var nextSegment: Song.DisplaySegment? {
        let segs = segments
        guard let current = currentSegment, let idx = segs.firstIndex(of: current) else { return nil }
        let after = segs.index(after: idx)
        guard after < segs.endIndex else { return nil }
        return segs[after...].first(where: { !$0.chord.isNone }) ?? segs[after]
    }

    var body: some View {
        VStack(spacing: 0) {
            instrumentPicker
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)
            HStack(alignment: .top, spacing: 13) {
                mainCard
                sideColumn
                    .frame(width: 226)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .onAppear { activeBeat = beatForTime(player.currentTime) }
        .onReceive(player.$currentTime) { time in
            let b = beatForTime(time)
            if b != activeBeat { activeBeat = b }
        }
    }

    private func beatForTime(_ t: Double) -> Int {
        guard song.beatCount > 0 else { return 0 }
        return max(0, min(song.beatCount - 1, song.beatIndex(at: max(0, t))))
    }

    // MARK: Instrument picker

    private var instrumentPicker: some View {
        HStack(spacing: 6) {
            ForEach(Instrument.allCases) { inst in
                let selected = model.instrument == inst
                Button {
                    model.instrument = inst
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: inst.symbolName)
                            .font(.system(size: 11, weight: .bold))
                        Text(inst.displayName)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(selected ? Color.white : Theme.textDim)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.05)))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(selected ? Color.clear : Theme.border, lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            Text(T("El diagrama sigue el acorde que suena"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .lineLimit(1)
        }
    }

    // MARK: Main card

    private var mainCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.035))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
            if let seg = currentSegment {
                MainChordContent(song: song, segment: seg, instrument: model.instrument, flats: flats)
                    .id("\(seg.chord.canonical)-\(model.instrument.rawValue)")
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.94).combined(with: .opacity),
                        removal: .opacity
                    ))
            } else {
                Text(T("Sin acordes"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: currentSegment?.chord)
        .animation(.easeInOut(duration: 0.22), value: model.instrument)
    }

    // MARK: Side column

    private var sideColumn: some View {
        VStack(spacing: 12) {
            nextCard
            progressionCard
        }
    }

    private var nextCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel(text: T("A continuación"))
            if let next = nextSegment {
                Text(next.chord.name(preferFlats: flats))
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                InstrumentDiagramView(chord: next.chord, instrument: model.instrument, compact: true)
                    .frame(height: model.instrument == .piano ? 66 : 104)
                    .frame(maxWidth: .infinity)
                    .opacity(0.92)
                Text(TF("Empieza en el compás %d", next.startBeat / beatsPerBar + 1))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
            } else {
                Text(T("Final"))
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textDim)
                Text(T("No hay más cambios de acorde"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    private var progressionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: T("Progresión"))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(segments) { seg in
                            segmentRow(seg)
                                .id(seg.startBeat)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: currentSegment?.startBeat) { _, newValue in
                    guard let newValue else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
                .onAppear {
                    if let start = currentSegment?.startBeat { proxy.scrollTo(start, anchor: .center) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    private func segmentRow(_ seg: Song.DisplaySegment) -> some View {
        let active = currentSegment?.startBeat == seg.startBeat
        let bar = seg.startBeat / beatsPerBar + 1
        return Button {
            model.seekToBeat(seg.startBeat)
            activeBeat = seg.startBeat
        } label: {
            HStack(spacing: 6) {
                Text(seg.chord.name(preferFlats: flats))
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(active ? Color.white : Theme.text.opacity(0.9))
                    .frame(width: 58, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(TF("compás %d", bar))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(active ? Color.white.opacity(0.85) : Theme.textFaint)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if active {
                    Image(systemName: "waveform")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Main chord content

struct MainChordContent: View {
    let song: Song
    let segment: Song.DisplaySegment
    let instrument: Instrument
    let flats: Bool

    private var chord: ChordSymbol { segment.chord }

    private var notesText: String {
        guard chord.root != nil else { return "" }
        let names = flats ? ChordSymbol.flatNames : ChordSymbol.sharpNames
        return chord.pitchClasses.map { names[$0] }.joined(separator: " ")
    }

    private var subtitle: String {
        if chord.isNone { return T("Sin acorde · silencio o solo percusión") }
        return TF("%@ · %@ · notas: %@", chord.quality.spanishName, chord.formulaText, notesText)
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(T("AHORA SUENA"))
                .font(.decoLabel(10, weight: .bold))
                .tracking(3.0)
                .foregroundStyle(Theme.brassBright.opacity(0.9))
                .padding(.top, 4)
            Text(chord.name(preferFlats: flats))
                .font(.decoDisplay(74))
                .foregroundStyle(
                    LinearGradient(colors: [Color(hex: 0xF8F0DF), Color(hex: 0xE8C67E)], startPoint: .top, endPoint: .bottom)
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 16)
            Text(subtitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textDim)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 12)
            InstrumentDiagramView(chord: chord, instrument: instrument)
                .frame(maxWidth: 620)
                .frame(height: instrument == .piano ? 170 : 228)
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
                .padding(.bottom, 12)
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var footer: some View {
        if !instrument.isPiano, !chord.isNone, let shape = ChordShapes.shape(for: chord, instrument: instrument) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.cyan)
                    Text(shape.tabText)
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 11)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.cyan.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.cyan.opacity(0.28), lineWidth: 1))
                .help(T("Dedos por cuerda (x = no tocar, 0 = al aire)"))

                if shape.baseFret > 1 {
                    InfoPill(icon: "arrow.up.and.down", text: TF("Traste %d", Int(shape.baseFret)), tint: Theme.violet)
                }
                Text(TF("Cuerdas: %@", instrument.stringLabels.joined(separator: " ")))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(1)
            }
        } else if instrument.isPiano && !chord.isNone {
            Text(TF("Teclas iluminadas: %@ · la raíz (%@) se marca en rosa", notesText, chord.root.map { (flats ? ChordSymbol.flatNames : ChordSymbol.sharpNames)[$0] } ?? ""))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// MARK: - Instrument diagram dispatcher

struct InstrumentDiagramView: View {
    let chord: ChordSymbol
    let instrument: Instrument
    var compact: Bool = false

    var body: some View {
        Group {
            if chord.isNone {
                Text(T("—"))
                    .font(.system(size: compact ? 22 : 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if instrument.isPiano {
                PianoDiagramView(chord: chord)
            } else {
                FretboardDiagramView(chord: chord, instrument: instrument)
            }
        }
    }
}

// MARK: - Fretboard diagram (guitar / ukulele / mandolin)

struct FretboardDiagramView: View {
    let chord: ChordSymbol
    let instrument: Instrument

    var body: some View {
        Canvas { context, size in
            draw(context: &context, size: size)
        }
        .accessibilityLabel(Text(TF("Diagrama de %@ para %@", chord.canonical, instrument.displayName)))
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        guard let shape = ChordShapes.shape(for: chord, instrument: instrument) else {
            context.draw(Text(T("—")).font(.system(size: 28, weight: .heavy)).foregroundColor(Theme.textFaint), at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }
        let frets = shape.frets
        let stringCount = frets.count
        let spaces = instrument.fretSpaces
        let base = shape.baseFret
        let movable = base > 1

        let left: CGFloat = movable ? 38 : 18
        let right: CGFloat = 18
        let top: CGFloat = 40
        let bottom: CGFloat = size.height - 22
        let availWidth = max(10, size.width - left - right)
        let spacingX = stringCount > 1 ? availWidth / CGFloat(stringCount - 1) : 0
        let fretSpacing = max(10, (bottom - top) / CGFloat(spaces))
        let dotRadius = min(13.5, min(spacingX * 0.34, fretSpacing * 0.38))

        func x(_ i: Int) -> CGFloat { left + CGFloat(i) * spacingX }
        func rowCenter(_ rel: Int) -> CGFloat { top + (CGFloat(rel) - 0.5) * fretSpacing }

        // Fretboard backing.
        let boardRect = CGRect(x: x(0) - 10, y: top, width: x(stringCount - 1) - x(0) + 20, height: bottom - top)
        context.fill(Path(roundedRect: boardRect, cornerRadius: 8), with: .color(Theme.brass.opacity(0.07)))

        // Frets.
        for k in 0...spaces {
            let y = top + CGFloat(k) * fretSpacing
            var line = Path()
            line.move(to: CGPoint(x: x(0) - 8, y: y))
            line.addLine(to: CGPoint(x: x(stringCount - 1) + 8, y: y))
            let thickness: CGFloat = k == 0 ? 4.0 : 1.0
            context.stroke(line, with: .color(k == 0 ? Theme.paper.opacity(0.92) : Theme.brass.opacity(0.32)), lineWidth: thickness)
        }

        // Strings.
        for i in 0..<stringCount {
            var line = Path()
            line.move(to: CGPoint(x: x(i), y: top - 3))
            line.addLine(to: CGPoint(x: x(i), y: bottom))
            let thickness = max(1.1, 2.5 - CGFloat(i) * (stringCount > 4 ? 0.22 : 0.35))
            context.stroke(line, with: .color(Theme.brassBright.opacity(0.38)), lineWidth: thickness)
        }

        // Fret number when the shape is movable.
        if movable {
            let label = Text("\(base)").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundColor(Theme.textDim)
            context.draw(label, at: CGPoint(x: 15, y: rowCenter(1)), anchor: .center)
            let fr = Text(T("fr")).font(.system(size: 8, weight: .bold)).foregroundColor(Theme.textFaint)
            context.draw(fr, at: CGPoint(x: 15, y: rowCenter(1) + 13), anchor: .center)
        }

        // Open / muted markers above the nut.
        let markerY = top - 21
        for i in 0..<stringCount {
            let f = frets[i]
            if f < 0 {
                var p = Path()
                let s: CGFloat = 4.6
                p.move(to: CGPoint(x: x(i) - s, y: markerY - s))
                p.addLine(to: CGPoint(x: x(i) + s, y: markerY + s))
                p.move(to: CGPoint(x: x(i) + s, y: markerY - s))
                p.addLine(to: CGPoint(x: x(i) - s, y: markerY + s))
                context.stroke(p, with: .color(Theme.textDim.opacity(0.9)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            } else if f == 0 {
                let rect = CGRect(x: x(i) - 5.2, y: markerY - 5.2, width: 10.4, height: 10.4)
                context.stroke(Path(ellipseIn: rect), with: .color(Theme.text.opacity(0.9)), lineWidth: 1.7)
            }
        }

        // Barre detection: no open strings, and the lowest fret sits on both outer sounding strings.
        let gradient = Gradient(colors: [Color(hex: 0xE8C67E), Color(hex: 0x9E3040)])
        let hasOpen = frets.contains(0)
        let sounding = frets.indices.filter { frets[$0] >= 0 }
        var barreRange: ClosedRange<Int>? = nil
        var barreFret: Int? = nil
        if !hasOpen, let first = sounding.first, let last = sounding.last, last > first {
            let minF = sounding.map { frets[$0] }.min() ?? 0
            let minCount = sounding.filter { frets[$0] == minF }.count
            if frets[first] == minF && frets[last] == minF && minCount >= 2 {
                let rel = minF - base + 1
                if rel >= 1 && rel <= spaces {
                    barreRange = first...last
                    barreFret = minF
                }
            }
        }

        if let range = barreRange, let barreF = barreFret {
            let rel = barreF - base + 1
            let cy = rowCenter(rel)
            let r = dotRadius * 0.92
            let barRect = CGRect(x: x(range.lowerBound) - r, y: cy - r, width: x(range.upperBound) - x(range.lowerBound) + 2 * r, height: 2 * r)
            let barPath = Path(roundedRect: barRect, cornerRadius: r)
            context.fill(barPath, with: .linearGradient(gradient, startPoint: CGPoint(x: barRect.minX, y: 0), endPoint: CGPoint(x: barRect.maxX, y: 0)))
            context.stroke(barPath, with: .color(Color.white.opacity(0.22)), lineWidth: 1)
            let finger = max(1, shape.fingers[range.lowerBound])
            let fingerText = Text("\(finger)").font(.system(size: 11.5, weight: .heavy, design: .rounded)).foregroundColor(.white)
            context.draw(fingerText, at: CGPoint(x: (x(range.lowerBound) + x(range.upperBound)) / 2, y: cy), anchor: .center)
        }

        // Dots for remaining fretted strings.
        for i in 0..<stringCount {
            let f = frets[i]
            guard f > 0 else { continue }
            if let range = barreRange, range.contains(i), f == barreFret { continue }
            let rel = f - base + 1
            guard rel >= 1 && rel <= spaces else { continue }
            let cx = x(i), cy = rowCenter(rel)
            let dotRect = CGRect(x: cx - dotRadius, y: cy - dotRadius, width: 2 * dotRadius, height: 2 * dotRadius)
            let dotPath = Path(ellipseIn: dotRect)
            context.fill(dotPath, with: .linearGradient(gradient, startPoint: CGPoint(x: cx - dotRadius, y: cy - dotRadius), endPoint: CGPoint(x: cx + dotRadius, y: cy + dotRadius)))
            context.stroke(dotPath, with: .color(Color.white.opacity(0.28)), lineWidth: 1)
            let finger = shape.fingers[i]
            if finger > 0 && dotRadius >= 9.5 {
                let t = Text("\(finger)").font(.system(size: 11.5, weight: .heavy, design: .rounded)).foregroundColor(.white)
                context.draw(t, at: CGPoint(x: cx, y: cy), anchor: .center)
            }
        }

        // String names under the board.
        let labels = instrument.stringLabels
        if labels.count == stringCount {
            for i in 0..<stringCount {
                let t = Text(labels[i]).font(.system(size: 9, weight: .bold, design: .rounded)).foregroundColor(Theme.textFaint)
                context.draw(t, at: CGPoint(x: x(i), y: bottom + 13), anchor: .center)
            }
        }
    }
}

// MARK: - Piano diagram

struct PianoDiagramView: View {
    let chord: ChordSymbol

    private static let whiteOffsets: [(pc: Int, whiteIndex: Int)] = [(0, 0), (2, 1), (4, 2), (5, 3), (7, 4), (9, 5), (11, 6)]
    private static let blackKeys: [(pc: Int, afterWhite: Int)] = [(1, 0), (3, 1), (6, 3), (8, 4), (10, 5)]

    var body: some View {
        Canvas { context, size in
            draw(context: &context, size: size)
        }
        .accessibilityLabel(Text(TF("Teclado de piano con el acorde %@", chord.canonical)))
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let notes = Set(chord.pianoNotes())
        let rootPC = chord.root
        let octaves = 3
        let whiteCount = 7 * octaves
        let whiteW = size.width / CGFloat(whiteCount)
        let height = size.height
        let gap: CGFloat = max(1.5, whiteW * 0.045)

        // White keys.
        for oct in 0..<octaves {
            for w in Self.whiteOffsets {
                let idx = oct * 7 + w.whiteIndex
                let midi = 48 + oct * 12 + w.pc
                let rect = CGRect(x: CGFloat(idx) * whiteW + gap / 2, y: 0, width: whiteW - gap, height: height)
                let path = Path(roundedRect: rect, cornerRadius: 4)
                let highlighted = notes.contains(midi)
                let isRoot = highlighted && w.pc == rootPC
                if highlighted {
                    let colors: [Color] = isRoot ? [Color(hex: 0xD06A7A), Color(hex: 0x8E2B3A)] : [Color(hex: 0x3E9C95), Color(hex: 0x1F5F63)]
                    context.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: height)))
                } else {
                    context.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: 0xF5ECD9), Color(hex: 0xDCD0B8)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: height)))
                }
                context.stroke(path, with: .color(Color.black.opacity(0.35)), lineWidth: 1)
                if highlighted {
                    let name = (chord.root == nil ? ChordSymbol.sharpNames[w.pc] : ChordSymbol.sharpNames[w.pc])
                    let t = Text(name).font(.system(size: max(8, min(13, whiteW * 0.38)), weight: .heavy, design: .rounded)).foregroundColor(.white)
                    context.draw(t, at: CGPoint(x: rect.midX, y: height - 14), anchor: .center)
                } else if w.pc == 0 {
                    let t = Text("C\(oct + 3)").font(.system(size: max(6.5, min(9, whiteW * 0.26)), weight: .semibold, design: .rounded)).foregroundColor(Color.black.opacity(0.32))
                    context.draw(t, at: CGPoint(x: rect.midX, y: height - 11), anchor: .center)
                }
            }
        }

        // Black keys.
        let blackW = whiteW * 0.62
        let blackH = height * 0.60
        for oct in 0..<octaves {
            for b in Self.blackKeys {
                let idx = oct * 7 + b.afterWhite
                let midi = 48 + oct * 12 + b.pc
                let cx = CGFloat(idx + 1) * whiteW
                let rect = CGRect(x: cx - blackW / 2, y: 0, width: blackW, height: blackH)
                let path = Path(roundedRect: rect, cornerRadius: 3.5)
                let highlighted = notes.contains(midi)
                let isRoot = highlighted && b.pc == rootPC
                if highlighted {
                    let colors: [Color] = isRoot ? [Color(hex: 0xE08A97), Color(hex: 0x8E2B3A)] : [Color(hex: 0x55B8B0), Color(hex: 0x236A6E)]
                    context.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: blackH)))
                } else {
                    context.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: 0x22384A), Color(hex: 0x080F16)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: blackH)))
                }
                context.stroke(path, with: .color(Color.black.opacity(0.55)), lineWidth: 1)
                if highlighted {
                    let name = ChordSymbol.sharpNames[b.pc]
                    let t = Text(name).font(.system(size: max(6.5, min(10, blackW * 0.36)), weight: .heavy, design: .rounded)).foregroundColor(.white)
                    context.draw(t, at: CGPoint(x: rect.midX, y: blackH - 11), anchor: .center)
                }
            }
        }
    }
}
