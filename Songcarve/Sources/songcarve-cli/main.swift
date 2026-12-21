import Foundation
import AVFoundation
import SongcarveCore

func formatTime(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    return String(format: "%d:%02d", total / 60, total % 60)
}

func printUsage() {
    print("""
    songcarve-cli — motor de Songcarve

    Uso:
      songcarve-cli analyze <archivo> [--json] [--quiet]
      songcarve-cli shapes
      songcarve-cli search <consulta> [--both | --sc]
      songcarve-cli lyrics <título> <artista> [duración]
      songcarve-cli suno-check <cookie __client>
      songcarve-cli export-pdf  <carpetaBiblioteca> <salida.pdf> [título] [--transpose N] [--capo N] [--simplify]
      songcarve-cli export-midi <carpetaBiblioteca> <salida.mid> [título] [--transpose N] [--capo N] [--simplify]
    """)
}

func findSong(in store: LibraryStore, titleFilter: String?) -> Song? {
    let songs = store.loadSongs().sorted { $0.dateAdded > $1.dateAdded }
    guard let filter = titleFilter, !filter.isEmpty else { return songs.first }
    let folded = filter.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    return songs.first { $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(folded) }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { printUsage(); exit(1) }

switch cmd {
case "analyze":
    guard args.count >= 2 else { printUsage(); exit(1) }
    let url = URL(fileURLWithPath: args[1])
    let asJSON = args.contains("--json")
    let quiet = args.contains("--quiet")
    let t0 = Date()
    var lastStage = ""
    do {
        let analysis = try ChordAnalyzer.analyze(url: url) { p, stage in
            if !quiet && (stage != lastStage || p >= 1.0) {
                lastStage = stage
                FileHandle.standardError.write(String(format: "\r%@ %3.0f%%", stage, p * 100).data(using: .utf8)!)
            }
        }
        if !quiet { FileHandle.standardError.write("\n".data(using: .utf8)!) }
        let elapsed = Date().timeIntervalSince(t0)
        if asJSON {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(analysis)
            print(String(data: data, encoding: .utf8)!)
        } else {
            print(String(format: "BPM: %.1f   Clave: %@   Duración análisis: %.1fs   Compases: %d   Beats: %d",
                         analysis.bpm, analysis.key.name(), elapsed, analysis.barCount, analysis.beats.count))
            var line = ""
            for bar in 0..<analysis.barCount {
                var cells: [String] = []
                for b in 0..<analysis.beatsPerBar {
                    let idx = bar * analysis.beatsPerBar + b
                    if idx < analysis.chords.count {
                        let c = ChordSymbol(canonical: analysis.chords[idx])?.name(preferFlats: analysis.key.preferFlats) ?? "?"
                        cells.append(c)
                    }
                }
                line += String(format: "%3d| ", bar + 1) + cells.joined(separator: " ") + "  |  "
                if (bar + 1) % 4 == 0 { print(line); line = "" }
            }
            if !line.isEmpty { print(line) }
            var merged: [String] = []
            var prev: String? = nil
            for c in analysis.chords {
                let name = ChordSymbol(canonical: c)?.name(preferFlats: analysis.key.preferFlats) ?? c
                if name != prev { merged.append(name); prev = name }
            }
            print("Progresión: " + merged.joined(separator: " | "))
        }
    } catch {
        FileHandle.standardError.write("\nError: \(error.localizedDescription)\n".data(using: .utf8)!)
        exit(1)
    }

case "shapes":
    var failures = 0
    for inst in Instrument.allCases where !inst.isPiano {
        for chord in ChordSymbol.all {
            guard let shape = ChordShapes.shape(for: chord, instrument: inst) else {
                print("MISSING \(inst.rawValue) \(chord.canonical)")
                failures += 1
                continue
            }
            let tuning = inst.openStrings
            var pcs = Set<Int>()
            var bass: Int? = nil
            for (i, f) in shape.frets.enumerated() where f >= 0 {
                let pc = (((tuning[i] + f) % 12) + 12) % 12
                pcs.insert(pc)
                if bass == nil { bass = pc }
            }
            let allowed = Set(chord.pitchClasses)
            let fifth = (chord.root! + 7) % 12
            let optionalFifth = chord.quality.intervals.count >= 4
            let strictlyRequired = optionalFifth ? allowed.subtracting([fifth]) : allowed
            if !pcs.isSubset(of: allowed) || !strictlyRequired.isSubset(of: pcs) || !pcs.contains(chord.root!) {
                print("BAD PCS \(inst.rawValue) \(chord.canonical): \(shape.tabText) -> \(pcs.sorted()) allowed \(allowed.sorted())")
                failures += 1
            }
            if inst.enforcesBassRoot, let b = bass, let r = chord.root, b != r && b != (r + 7) % 12 {
                print("BAD BASS \(inst.rawValue) \(chord.canonical): \(shape.tabText)")
                failures += 1
            }
        }
    }
    print("Formas verificadas: \(Instrument.allCases.filter { !$0.isPiano }.count * ChordSymbol.all.count) · fallos: \(failures)")
    for name in ["C", "G", "D", "A", "E", "F", "Am", "Em", "Dm", "Bm", "F#m", "Bb", "C7", "Gmaj7", "Am7", "Csus4", "Cdim", "C5"] {
        guard let c = ChordSymbol(canonical: name) else { continue }
        let g = ChordShapes.shape(for: c, instrument: .guitar)?.tabText ?? "-"
        let u = ChordShapes.shape(for: c, instrument: .ukulele)?.tabText ?? "-"
        let m = ChordShapes.shape(for: c, instrument: .mandolin)?.tabText ?? "-"
        let line = "\(name.padding(toLength: 6, withPad: " ", startingAt: 0)) guitarra[\(g)]  ukelele[\(u)]  mandolina[\(m)]"
        print(line)
    }

case "export-pdf", "export-midi":
    guard args.count >= 3 else { printUsage(); exit(1) }
    let store = LibraryStore(baseURL: URL(fileURLWithPath: args[1], isDirectory: true))
    var titleFilter: String? = nil
    var transpose = 0, capo = 0, simplify = false
    var i = 3
    while i < args.count {
        switch args[i] {
        case "--transpose": transpose = Int(args[i + 1]) ?? 0; i += 2
        case "--capo": capo = Int(args[i + 1]) ?? 0; i += 2
        case "--simplify": simplify = true; i += 1
        default: if titleFilter == nil { titleFilter = args[i] }; i += 1
        }
    }
    guard var song = findSong(in: store, titleFilter: titleFilter) else {
        print("No se encontró la canción en \(args[1])"); exit(1)
    }
    song.transpose = transpose; song.capo = capo; song.simplify = simplify
    let out = URL(fileURLWithPath: args[2])
    do {
        if cmd == "export-pdf" {
            guard PDFExporter.makePDF(song: song) != nil else { print("PDF falló"); exit(1) }
            try PDFExporter.writePDF(song: song, to: out)
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
            print("PDF: \(out.path) (\(size ?? 0) bytes) · \(song.title) · \(song.barCount) compases · \(song.keyDisplayName)")
        } else {
            try MIDIExporter.writeMIDI(song: song, to: out)
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
            print("MIDI: \(out.path) (\(size ?? 0) bytes) · \(song.title) · \(song.beatCount) tiempos")
        }
    } catch {
        print("Error: \(error.localizedDescription)"); exit(1)
    }

case "link":
    guard args.count >= 2, let url = URL(string: args[1]) else { printUsage(); exit(1) }
    let dir = URL(fileURLWithPath: args.count >= 3 ? args[2] : NSTemporaryDirectory() + "/songcarve-link-test", isDirectory: true)
    let sem = DispatchSemaphore(value: 0)
    Task {
        do {
            print("yt-dlp: \(LinkImporter.findYtDlp() ?? "no encontrado") · ffmpeg: \(LinkImporter.findFFmpeg() ?? "no encontrado")")
            let meta = try await LinkImporter.fetchMetadata(url: url) { stage in print("· \(stage)") }
            print("Título: \(meta.title)")
            print("Artista: \(meta.artist)")
            print("Duración: \(meta.duration ?? 0) s · Miniatura: \(meta.thumbnailURL?.absoluteString ?? "—")")
            var lastBucket = -1
            let file = try await LinkImporter.downloadAudio(url: url, into: dir, metadata: meta) { p, stage in
                let bucket = Int(p * 5)
                if bucket != lastBucket { lastBucket = bucket; print(String(format: "  %3.0f%% %@", p * 100, stage)) }
            }
            print("Archivo: \(file.path)")
            let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
            print("Tamaño: \((attrs?[.size] as? Int) ?? 0) bytes")
            if let thumb = meta.thumbnailURL {
                let data = await LinkImporter.fetchImageData(from: thumb)
                print("Miniatura descargada: \(data?.count ?? 0) bytes")
            }
        } catch {
            print("Error: \(error.localizedDescription)")
        }
        sem.signal()
    }
    sem.wait()

case "search":
    guard args.count >= 2 else { printUsage(); exit(1) }
    let source: SearchSource = args.contains("--both") ? .both : (args.contains("--sc") ? .soundcloud : .youtube)
    let sem = DispatchSemaphore(value: 0)
    Task {
        do {
            let t0 = Date()
            let results = try await SongSearch.search(query: args[1], source: source)
            print("\(results.count) resultados en \(String(format: "%.2f", Date().timeIntervalSince(t0))) s (\(source.title))")
            for (i, r) in results.enumerated() {
                print(String(format: "%2d. [%@] %@ — %@ (%@) %@ %@", i + 1, r.source.rawValue, r.title, r.artist, formatTime(r.duration), r.pageURL.absoluteString, r.thumbnailURL?.absoluteString ?? "-"))
            }
        } catch {
            print("Error: \(error.localizedDescription)")
        }
        sem.signal()
    }
    sem.wait()

case "suno-check":
    guard args.count >= 2 else { printUsage(); exit(1) }
    let sem = DispatchSemaphore(value: 0)
    Task {
        do {
            guard let token = SunoClient.normalizeClientToken(args[1]) else {
                print("Token no reconocido. Pega el valor de la cookie __client (o la cabecera Cookie completa)."); sem.signal(); return
            }
            print("Token normalizado: \(token.prefix(12))… (\(token.count) caracteres)")
            let (info, session) = try await SunoClient.fetchAccount(clientToken: token)
            print("Cuenta: \(info.title) · plan: \(info.plan ?? "—") · créditos: \(info.creditsLeft.map(String.init) ?? "—") · issuer: \(session.issuer)")
            let (songs, hasMore) = try await SunoClient.fetchSongs(clientToken: token, page: 0)
            print("Canciones: \(songs.count) (hay más: \(hasMore))")
            for s in songs.prefix(8) {
                print("  · \(s.title) — \(s.artist) (\(formatTime(s.duration))) audio: \(s.audioURL?.absoluteString ?? "nil")")
            }
        } catch {
            print("Error: \(error.localizedDescription)")
        }
        sem.signal()
    }
    sem.wait()

case "lyrics":
    guard args.count >= 3 else { printUsage(); exit(1) }
    let duration = args.count >= 4 ? (Double(args[3]) ?? 0) : 0
    let sem = DispatchSemaphore(value: 0)
    Task {
        do {
            if let lyrics = try await LyricsClient.fetch(title: args[1], artist: args[2], duration: duration) {
                print("synced=\(lyrics.isSynced) source=\(lyrics.source ?? "-") lines=\(lyrics.lines.count) instrumental=\(lyrics.instrumental)")
                for line in lyrics.lines.prefix(12) {
                    if let t = line.time {
                        print(String(format: "  [%7.2f] %@", t, line.text))
                    } else {
                        print("  \(line.text)")
                    }
                }
                if let idx = lyrics.lineIndex(at: duration > 60 ? duration / 2 : 10) {
                    print("mid index=\(idx) text=\(lyrics.lines[idx].text)")
                }
            } else {
                print("No lyrics found")
            }
        } catch {
            print("Error: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
        }
        sem.signal()
    }
    sem.wait()

case "stems":
    guard args.count >= 3 else { printUsage(); exit(1) }
    let input = URL(fileURLWithPath: args[1])
    let outDir = URL(fileURLWithPath: args[2], isDirectory: true)
    let t0 = Date()
    do {
        let urls = try StemSeparator.separate(url: input, outputDirectory: outDir) { p, stage in
            FileHandle.standardError.write(String(format: "\r%@ %3.0f%%", stage, p * 100).data(using: .utf8)!)
        }
        FileHandle.standardError.write("\n".data(using: .utf8)!)
        print(String(format: "Separadas 4 pistas en %.1fs", Date().timeIntervalSince(t0)))
        for stem in Stem.allCases {
            guard let u = urls[stem] else { continue }
            let size = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
            var dur = 0.0
            if let f = try? AVAudioFile(forReading: u) { dur = Double(f.length) / f.processingFormat.sampleRate }
            print(String(format: "  %@: %@ (%d bytes, %.2fs)", stem.rawValue, u.path, size ?? 0, dur))
        }
    } catch {
        print("Error: \(error.localizedDescription)"); exit(1)
    }

case "i18n-check":
    let missing = L10n.missingKeys()
    if missing.isEmpty { print("Traducciones completas: \(Translations.all.count) idiomas cargados, 0 claves ausentes.") }
    else { for (lang, keys) in missing { print("\(lang): faltan \(keys.count) claves -> \(keys.prefix(5).joined(separator: " | "))") } }

case "chords":
    for s in ["C", "C#m", "Bbmaj7", "F#7", "Asus4", "Gdim", "N.C.", "E5", "Dm7"] {
        guard let c = ChordSymbol(canonical: s) else { print("parse FAIL: \(s)"); continue }
        print("\(s) -> \(c.canonical) | flats: \(c.name(preferFlats: true)) | +2: \(c.transposed(by: 2).name(preferFlats: false)) | simple: \(c.simplified().canonical)")
    }
    print(MusicalKey(root: 7, isMinor: false).name(), "/", MusicalKey(root: 9, isMinor: true).name(preferFlats: true))

default:
    printUsage()
    exit(1)
}
