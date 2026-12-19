import Foundation
import CoreGraphics
import CoreText
import AppKit

// MARK: - PDF chord sheet

public enum PDFExporter {

    private static let pageSize = CGSize(width: 595.28, height: 841.89) // A4
    private static let margin: CGFloat = 42
    private static let ink = CGColor(red: 0.12, green: 0.10, blue: 0.22, alpha: 1)
    private static let muted = CGColor(red: 0.45, green: 0.44, blue: 0.55, alpha: 1)
    private static let accent = CGColor(red: 0.42, green: 0.27, blue: 0.88, alpha: 1)
    private static let cellFill = CGColor(red: 0.965, green: 0.955, blue: 0.995, alpha: 1)
    private static let cellStroke = CGColor(red: 0.86, green: 0.83, blue: 0.95, alpha: 1)

    /// Generates a printable chord sheet (A4, paginated) and returns the PDF data.
    public static func makePDF(song: Song) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        let info: [CFString: Any] = [
            kCGPDFContextTitle: "\(song.title) — Songcarve",
            kCGPDFContextAuthor: "Songcarve",
            kCGPDFContextCreator: T("Songcarve para macOS")
        ]
        guard let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else { return nil }

        let bars = song.barCount
        let beatsPerBar = max(1, song.beatsPerBar)
        let barsPerRow = 4
        let rowsPerPage = 8
        let rowsTotal = max(1, Int(ceil(Double(bars) / Double(barsPerRow))))
        let totalPages = max(1, Int(ceil(Double(rowsTotal) / Double(rowsPerPage))))

        let contentWidth = pageSize.width - 2 * margin
        let gap: CGFloat = 8
        let barWidth = (contentWidth - gap * CGFloat(barsPerRow - 1)) / CGFloat(barsPerRow)
        let rowHeight: CGFloat = 76
        let rowGap: CGFloat = 10
        let gridTop: CGFloat = 158

        for page in 0..<totalPages {
            ctx.beginPDFPage(nil)
            // White paper background.
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: pageSize))
            // Flip to top-left origin.
            ctx.saveGState()
            ctx.translateBy(x: 0, y: pageSize.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)

            if page == 0 {
                drawHeader(ctx, song: song)
            } else {
                drawText(ctx, "\(song.title) · \(song.displayArtist)", at: CGPoint(x: margin, y: 40),
                         font: pdfFont(9, .medium), color: muted)
            }

            let rowStart = page * rowsPerPage
            let rowEnd = min(rowsTotal, rowStart + rowsPerPage)
            for row in rowStart..<rowEnd {
                let y = gridTop + CGFloat(row - rowStart) * (rowHeight + rowGap)
                for col in 0..<barsPerRow {
                    let bar = row * barsPerRow + col
                    if bar >= bars { break }
                    let x = margin + CGFloat(col) * (barWidth + gap)
                    drawBar(ctx, song: song, bar: bar, beatsPerBar: beatsPerBar,
                            rect: CGRect(x: x, y: y, width: barWidth, height: rowHeight))
                }
            }

            // Footer
            let footer = TF("Songcarve · Página %d de %d", page + 1, totalPages)
            drawText(ctx, footer, at: CGPoint(x: margin, y: pageSize.height - 30),
                     font: pdfFont(8, .regular), color: muted)
            if page == totalPages - 1 {
                let note = T("Acordes estimados automáticamente: úsalos como guía y corrige lo que haga falta en la app.")
                drawRightText(ctx, note, rightX: pageSize.width - margin, y: pageSize.height - 30,
                              font: pdfFont(8, .regular), color: muted)
            }
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    @discardableResult
    public static func writePDF(song: Song, to url: URL) throws -> Bool {
        guard let data = makePDF(song: song) else { return false }
        try data.write(to: url, options: .atomic)
        return true
    }

    // MARK: Drawing helpers (top-left origin coordinate space)

    private static func drawHeader(_ ctx: CGContext, song: Song) {
        let brandFont = pdfFont(9, .heavy)
        drawText(ctx, "SONGCARVE", at: CGPoint(x: margin, y: 34), font: brandFont, color: accent, kern: 2.2)
        drawRightText(ctx, T("acordes locales · sin límites"), rightX: pageSize.width - margin, y: 34,
                      font: pdfFont(8.5, .medium), color: muted)

        // Song title (shrink to fit one line).
        var titleSize: CGFloat = 24
        var titleFont = pdfFont(titleSize, .bold)
        var titleWidth = textWidth(song.title, font: titleFont)
        while titleWidth > pageSize.width - 2 * margin && titleSize > 13 {
            titleSize -= 1
            titleFont = pdfFont(titleSize, .bold)
            titleWidth = textWidth(song.title, font: titleFont)
        }
        drawText(ctx, song.title, at: CGPoint(x: margin, y: 58), font: titleFont, color: ink)
        drawText(ctx, song.displayArtist, at: CGPoint(x: margin, y: 92),
                 font: pdfFont(12.5, .medium), color: muted)

        var parts: [String] = []
        if let a = song.analysis {
            parts.append(TF("Clave: %@", song.keyDisplayName))
            parts.append(TF("Tempo: %.0f BPM", a.bpm))
            parts.append(TF("Compases: %d", a.barCount))
        }
        if song.capo != 0 { parts.append(TF("Cejilla: %d", song.capo)) }
        if song.transpose != 0 { parts.append(TF("Transporte: %+d", song.transpose)) }
        if song.simplify { parts.append(T("Acordes simplificados")) }
        drawText(ctx, parts.joined(separator: "   ·   "), at: CGPoint(x: margin, y: 116),
                 font: pdfFont(9.5, .medium), color: ink.copy(alpha: 0.75) ?? ink)

        // Divider
        ctx.setStrokeColor(cellStroke)
        ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: margin, y: 138))
        ctx.addLine(to: CGPoint(x: pageSize.width - margin, y: 138))
        ctx.strokePath()
    }

    private static func drawBar(_ ctx: CGContext, song: Song, bar: Int, beatsPerBar: Int, rect: CGRect) {
        let path = CGPath(roundedRect: rect, cornerWidth: 9, cornerHeight: 9, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(cellFill)
        ctx.setStrokeColor(cellStroke)
        ctx.setLineWidth(1)
        ctx.drawPath(using: .fillStroke)

        // Bar number
        drawText(ctx, "\(bar + 1)", at: CGPoint(x: rect.minX + 7, y: rect.minY + 6),
                 font: pdfFont(7.5, .semibold), color: muted)

        let cellWidth = rect.width / CGFloat(beatsPerBar)
        let flats = song.preferFlatsDisplay
        for beatInBar in 0..<beatsPerBar {
            let beat = bar * beatsPerBar + beatInBar
            guard beat < song.beatCount else { break }
            let chord = song.displayChord(at: beat, preferFlats: flats)
            let previous: ChordSymbol? = beat > 0 ? song.displayChord(at: beat - 1, preferFlats: flats) : nil
            let isChange = beatInBar == 0 || previous != chord
            let x = rect.minX + CGFloat(beatInBar) * cellWidth

            // Beat tick marks along the bottom.
            let dotX = x + cellWidth / 2
            let dotY = rect.maxY - 11
            let isFirstBeat = beatInBar == 0
            ctx.setFillColor((isFirstBeat ? accent : cellStroke).copy(alpha: isFirstBeat ? 0.85 : 1) ?? cellStroke)
            ctx.fillEllipse(in: CGRect(x: dotX - (isFirstBeat ? 2.2 : 1.6), y: dotY - (isFirstBeat ? 2.2 : 1.6),
                                       width: isFirstBeat ? 4.4 : 3.2, height: isFirstBeat ? 4.4 : 3.2))
            if beatInBar > 0 {
                ctx.setStrokeColor(cellStroke.copy(alpha: 0.6) ?? cellStroke)
                ctx.setLineWidth(0.5)
                ctx.move(to: CGPoint(x: x, y: rect.minY + 16))
                ctx.addLine(to: CGPoint(x: x, y: rect.maxY - 18))
                ctx.strokePath()
            }
            guard isChange else { continue }
            let name = chord.name(preferFlats: flats)
            let isNone = chord.isNone
            // Shrink chord labels that do not fit the cell.
            var fontSize: CGFloat = 16
            var font = pdfFont(fontSize, .heavy)
            let maxWidth = cellWidth - 8
            while textWidth(name, font: font) > maxWidth && fontSize > 9 {
                fontSize -= 1
                font = pdfFont(fontSize, .heavy)
            }
            let w = textWidth(name, font: font)
            let tx = x + max(4, (cellWidth - w) / 2)
            drawText(ctx, name, at: CGPoint(x: tx, y: rect.minY + 26), font: font,
                     color: isNone ? muted : ink)
        }
    }

    private static func pdfFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        if L10n.language == .zh {
            let name = weight.rawValue >= NSFont.Weight.semibold.rawValue ? "PingFangSC-Semibold" : "PingFangSC-Regular"
            if let f = NSFont(name: name, size: size) { return f }
            if let f = NSFont(name: "PingFang SC", size: size) { return f }
        }
        return .systemFont(ofSize: size, weight: weight)
    }

    private static func attributes(font: NSFont, color: CGColor, kern: CGFloat = 0) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor(cgColor: color) ?? NSColor.black, .kern: kern]
    }

    private static func textWidth(_ string: String, font: NSFont, kern: CGFloat = 0) -> CGFloat {
        let attr = NSAttributedString(string: string, attributes: attributes(font: font, color: ink, kern: kern))
        let line = CTLineCreateWithAttributedString(attr)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func drawText(_ ctx: CGContext, _ string: String, at point: CGPoint, font: NSFont, color: CGColor, kern: CGFloat = 0) {
        let attr = NSAttributedString(string: string, attributes: attributes(font: font, color: color, kern: kern))
        let line = CTLineCreateWithAttributedString(attr)
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = point
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawRightText(_ ctx: CGContext, _ string: String, rightX: CGFloat, y: CGFloat, font: NSFont, color: CGColor) {
        let w = textWidth(string, font: font)
        drawText(ctx, string, at: CGPoint(x: rightX - w, y: y), font: font, color: color)
    }
}

// MARK: - Standard MIDI file export

public enum MIDIExporter {

    /// Builds a Format-0 MIDI file with the song's displayed chords (one chord per beat).
    public static func makeMIDI(song: Song) -> Data {
        let ppq = 480
        var events: [(tick: Int, priority: Int, bytes: [UInt8])] = []

        func meta(_ tick: Int, _ type: UInt8, _ payload: [UInt8]) {
            events.append((tick, 0, [0xFF, type] + variableLength(payload.count) + payload))
        }
        let bpm = song.analysis?.bpm ?? 120
        let micros = Int((60_000_000.0 / max(20.0, bpm)).rounded())
        meta(0, 0x03, Array(song.title.utf8)) // track name
        meta(0, 0x51, [UInt8((micros >> 16) & 0xFF), UInt8((micros >> 8) & 0xFF), UInt8(micros & 0xFF)])
        meta(0, 0x58, [UInt8(song.beatsPerBar), 2, 24, 8])
        let sf = keySignature(song: song)
        meta(0, 0x59, [UInt8(bitPattern: Int8(sf)), song.analysis?.keyIsMinor == true ? 1 : 0])

        let flats = song.preferFlatsDisplay
        let beatCount = song.beatCount
        for beat in 0..<beatCount {
            let chord = song.displayChord(at: beat, preferFlats: flats)
            let start = beat * ppq
            let length = Int(Double(ppq) * 0.9)
            let end = start + length
            guard let root = chord.root else { continue }
            let base = 60 + root // C4..B4
            let notes = chord.quality.intervals.map { min(127, base + $0) }
            for n in notes { events.append((end, 1, [0x80, UInt8(n), 0])) }
            for n in notes { events.append((start, 2, [0x90, UInt8(n), 84])) }
        }
        let endTick = max(ppq, beatCount * ppq)
        events.append((endTick, 9, [0xFF, 0x2F, 0x00]))

        events.sort { a, b in
            if a.tick != b.tick { return a.tick < b.tick }
            return a.priority < b.priority
        }

        var track: [UInt8] = []
        var lastTick = 0
        for ev in events {
            track += variableLength(max(0, ev.tick - lastTick))
            track += ev.bytes
            lastTick = ev.tick
        }
        var data = Data()
        data.append(contentsOf: Array("MThd".utf8))
        data.append(contentsOf: [0, 0, 0, 6, 0, 0, 0, 1, UInt8((ppq >> 8) & 0xFF), UInt8(ppq & 0xFF)])
        data.append(contentsOf: Array("MTrk".utf8))
        let len = track.count
        data.append(contentsOf: [UInt8((len >> 24) & 0xFF), UInt8((len >> 16) & 0xFF), UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)])
        data.append(contentsOf: track)
        return data
    }

    public static func writeMIDI(song: Song, to url: URL) throws {
        try makeMIDI(song: song).write(to: url, options: .atomic)
    }

    private static func variableLength(_ value: Int) -> [UInt8] {
        var v = max(0, value)
        var buffer: [UInt8] = [UInt8(v & 0x7F)]
        v >>= 7
        while v > 0 {
            buffer.insert(UInt8((v & 0x7F) | 0x80), at: 0)
            v >>= 7
        }
        return buffer
    }

    private static func keySignature(song: Song) -> Int {
        guard let a = song.analysis else { return 0 }
        let root = ((a.keyRoot + song.transpose - song.capo) % 12 + 12) % 12
        let majorSF = [0: 0, 7: 1, 2: 2, 9: 3, 4: 4, 11: 5, 6: 6, 5: -1, 10: -2, 3: -3, 8: -4, 1: -5]
        let minorSF = [9: 0, 4: 1, 11: 2, 6: 3, 1: 4, 8: 5, 3: 6, 2: -1, 7: -2, 0: -3, 5: -4, 10: -5]
        return a.keyIsMinor ? (minorSF[root] ?? 0) : (majorSF[root] ?? 0)
    }
}
