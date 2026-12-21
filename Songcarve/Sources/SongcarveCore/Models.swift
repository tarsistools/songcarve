import Foundation

// MARK: - Chord qualities

public enum ChordQuality: String, Codable, CaseIterable, Hashable, Sendable {
    case major = ""
    case minor = "m"
    case dominant7 = "7"
    case minor7 = "m7"
    case major7 = "maj7"
    case sus4 = "sus4"
    case sus2 = "sus2"
    case diminished = "dim"
    case power = "5"

    /// Semitone intervals from the root.
    public var intervals: [Int] {
        switch self {
        case .major: return [0, 4, 7]
        case .minor: return [0, 3, 7]
        case .dominant7: return [0, 4, 7, 10]
        case .minor7: return [0, 3, 7, 10]
        case .major7: return [0, 4, 7, 11]
        case .sus4: return [0, 5, 7]
        case .sus2: return [0, 2, 7]
        case .diminished: return [0, 3, 6]
        case .power: return [0, 7]
        }
    }

    public var displaySuffix: String { rawValue }

    public var spanishName: String {
        switch self {
        case .major: return T("Mayor")
        case .minor: return T("Menor")
        case .dominant7: return T("Séptima")
        case .minor7: return T("Menor 7")
        case .major7: return T("Séptima mayor")
        case .sus4: return "Sus4"
        case .sus2: return "Sus2"
        case .diminished: return T("Disminuido")
        case .power: return T("Quinta")
        }
    }

    /// Order used in pickers.
    public static let pickerOrder: [ChordQuality] = [.major, .minor, .dominant7, .minor7, .major7, .sus4, .sus2, .diminished, .power]
}

// MARK: - Chord symbol

public struct ChordSymbol: Hashable, Codable, Sendable {
    /// Pitch class 0...11 (C = 0). `nil` means "N.C." (no chord).
    public var root: Int?
    public var quality: ChordQuality

    public static let none = ChordSymbol(root: nil, quality: .major)

    public static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    public static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    public init(root: Int?, quality: ChordQuality) {
        if let r = root {
            self.root = ((r % 12) + 12) % 12
        } else {
            self.root = nil
        }
        self.quality = quality
    }

    /// Parses canonical (sharp-based) chord names such as "C", "F#m", "Bb7", "N.C.".
    public init?(canonical: String) {
        let s = canonical.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == "N" || s == "N.C." || s == "N.C" || s == "NC" || s.uppercased() == "N.C." {
            self = .none
            return
        }
        var best: (len: Int, pc: Int, quality: ChordQuality)?
        // Try sharp names and flat names; prefer the longest root match ("C#" over "C").
        for names in [ChordSymbol.sharpNames, ChordSymbol.flatNames] {
            for (pc, n) in names.enumerated() where s.hasPrefix(n) {
                let rest = String(s.dropFirst(n.count))
                if let q = ChordQuality(rawValue: rest) {
                    if best == nil || n.count > best!.len {
                        best = (n.count, pc, q)
                    }
                }
            }
        }
        guard let match = best else { return nil }
        self.init(root: match.pc, quality: match.quality)
    }

    public var canonical: String {
        guard let r = root else { return "N.C." }
        return ChordSymbol.sharpNames[r] + quality.rawValue
    }

    public func name(preferFlats: Bool) -> String {
        guard let r = root else { return "N.C." }
        let names = preferFlats ? ChordSymbol.flatNames : ChordSymbol.sharpNames
        return names[r] + quality.rawValue
    }

    public var isNone: Bool { root == nil }

    public func transposed(by semitones: Int) -> ChordSymbol {
        guard let r = root else { return self }
        return ChordSymbol(root: r + semitones, quality: quality)
    }

    /// Simplifies extensions so beginners can play along (7ths/sus → triads).
    public func simplified() -> ChordSymbol {
        guard let r = root else { return self }
        switch quality {
        case .major, .minor: return self
        case .dominant7, .major7, .sus4, .sus2, .power: return ChordSymbol(root: r, quality: .major)
        case .minor7, .diminished: return ChordSymbol(root: r, quality: .minor)
        }
    }

    /// Pitch classes (0...11) that belong to the chord.
    public var pitchClasses: [Int] {
        guard let r = root else { return [] }
        return quality.intervals.map { (r + $0) % 12 }
    }

    /// All chords offered in the editor: 12 roots × qualities in picker order.
    public static let all: [ChordSymbol] = {
        var result: [ChordSymbol] = []
        for q in ChordQuality.pickerOrder {
            for r in 0..<12 {
                result.append(ChordSymbol(root: r, quality: q))
            }
        }
        return result
    }()
}

// MARK: - Key

public struct MusicalKey: Codable, Hashable, Sendable {
    public var root: Int
    public var isMinor: Bool

    public init(root: Int, isMinor: Bool) {
        self.root = ((root % 12) + 12) % 12
        self.isMinor = isMinor
    }

    /// Keys whose signature is conventionally written with flats.
    public var preferFlats: Bool {
        if isMinor {
            return [2, 7, 0, 5, 10, 3].contains(root) // Dm Gm Cm Fm Bbm Ebm
        } else {
            return [5, 10, 3, 8, 1, 6].contains(root) // F Bb Eb Ab Db Gb
        }
    }

    /// C major / A minor are neutral (no accidentals in the signature).
    public var isNeutral: Bool {
        isMinor ? root == 9 : root == 0
    }

    public func name(preferFlats: Bool? = nil) -> String {
        let flats = preferFlats ?? self.preferFlats
        let names = flats ? ChordSymbol.flatNames : ChordSymbol.sharpNames
        return "\(names[root]) \(T(isMinor ? "menor" : "mayor"))"
    }

    /// Relative minor / major name, e.g. "Em" for G major.
    public var relativeName: String {
        if isMinor {
            return ChordSymbol.sharpNames[(root + 3) % 12] + " mayor"
        } else {
            return ChordSymbol.sharpNames[(root + 9) % 12] + "m"
        }
    }
}

// MARK: - Analysis

public struct Analysis: Codable, Hashable, Sendable {
    public var bpm: Double
    /// Beat start times in seconds. Always a multiple of 4 (4/4 bars); beats[0] is a downbeat.
    public var beats: [Double]
    /// Canonical chord name per beat.
    public var chords: [String]
    public var keyRoot: Int
    public var keyIsMinor: Bool
    /// Downsampled absolute peaks (0...1) for the progress waveform.
    public var waveform: [Float]
    public var analyzedAt: Date
    public var beatsPerBar: Int

    public init(bpm: Double, beats: [Double], chords: [String], keyRoot: Int, keyIsMinor: Bool,
                waveform: [Float], analyzedAt: Date = Date(), beatsPerBar: Int = 4) {
        self.bpm = bpm
        self.beats = beats
        self.chords = chords
        self.keyRoot = keyRoot
        self.keyIsMinor = keyIsMinor
        self.waveform = waveform
        self.analyzedAt = analyzedAt
        self.beatsPerBar = beatsPerBar
    }

    public var key: MusicalKey { MusicalKey(root: keyRoot, isMinor: keyIsMinor) }
    public var barCount: Int { max(1, beats.count / max(1, beatsPerBar)) }
}

// MARK: - Song

public struct Song: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var artist: String
    public var duration: Double
    /// File name inside the library's Songs directory.
    public var fileName: String
    public var artworkFileName: String?
    public var sourceURL: String?
    public var originalFilename: String?
    public var dateAdded: Date
    public var isFavorite: Bool
    // Per-song practice settings
    public var transpose: Int
    public var capo: Int
    public var simplify: Bool
    /// User corrections: beat index → canonical chord (in sounding/original key domain).
    public var overrides: [Int: String]
    public var analysis: Analysis?
    /// AI-separated stems (vocals, drums, bass, other), when the user has run stem separation on this song.
    public var stems: StemSet?
    /// Synchronized (LRC) or plain lyrics for the song, when available.
    public var lyrics: Lyrics?
    /// Per-song visual sync compensation in milliseconds (nil → use the global default).
    public var syncOffsetMs: Double?

    public init(id: UUID = UUID(), title: String, artist: String, duration: Double = 0,
                fileName: String, artworkFileName: String? = nil, sourceURL: String? = nil,
                originalFilename: String? = nil, dateAdded: Date = Date(), isFavorite: Bool = false,
                transpose: Int = 0, capo: Int = 0, simplify: Bool = false,
                overrides: [Int: String] = [:], analysis: Analysis? = nil, stems: StemSet? = nil,
                lyrics: Lyrics? = nil, syncOffsetMs: Double? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.duration = duration
        self.fileName = fileName
        self.artworkFileName = artworkFileName
        self.sourceURL = sourceURL
        self.originalFilename = originalFilename
        self.dateAdded = dateAdded
        self.isFavorite = isFavorite
        self.transpose = transpose
        self.capo = capo
        self.simplify = simplify
        self.overrides = overrides
        self.analysis = analysis
        self.stems = stems
        self.lyrics = lyrics
        self.syncOffsetMs = syncOffsetMs
    }

    // MARK: Beat helpers

    public var beatsPerBar: Int { analysis?.beatsPerBar ?? 4 }
    public var barCount: Int { analysis?.barCount ?? 0 }
    public var beatCount: Int { analysis?.beats.count ?? 0 }

    public func beatTime(_ index: Int) -> Double {
        guard let a = analysis, !a.beats.isEmpty else { return 0 }
        return a.beats[max(0, min(index, a.beats.count - 1))]
    }

    public func beatDuration(_ index: Int) -> Double {
        guard let a = analysis, index >= 0, index < a.beats.count else { return 0.5 }
        let start = a.beats[index]
        let end: Double
        if index + 1 < a.beats.count {
            end = a.beats[index + 1]
        } else {
            let prev = index > 0 ? a.beats[index] - a.beats[index - 1] : 0.5
            end = start + min(max(prev, 0.15), 2.0)
        }
        return max(0.05, min(end, duration > start ? max(duration, start + 0.05) : end) - start)
    }

    /// Index of the beat currently active at `time`.
    public func beatIndex(at time: Double) -> Int {
        guard let a = analysis, !a.beats.isEmpty else { return 0 }
        if time < a.beats[0] { return 0 }
        var lo = 0, hi = a.beats.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if a.beats[mid] <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    public func barIndex(ofBeat beat: Int) -> Int { beat / max(1, beatsPerBar) }

    /// Effective sounding chord (original key) at a beat: override or detected.
    public func soundingChord(at beat: Int) -> ChordSymbol {
        if let ov = overrides[beat], let c = ChordSymbol(canonical: ov) { return c }
        guard let a = analysis, beat >= 0, beat < a.chords.count,
              let c = ChordSymbol(canonical: a.chords[beat]) else { return .none }
        return c
    }

    public var preferFlatsDisplay: Bool {
        guard let a = analysis else { return false }
        let soundingKey = MusicalKey(root: a.keyRoot + transpose - capo, isMinor: a.keyIsMinor)
        if !soundingKey.isNeutral { return soundingKey.preferFlats }
        // Neutral key: decide from the chords actually present.
        var flats = 0, sharps = 0
        if let an = analysis {
            for i in 0..<min(an.chords.count, 4000) {
                let c = soundingChord(at: i)
                guard let r = c.root else { continue }
                if [10, 3, 8, 1, 6].contains(r) { flats += 1 }
                if [6, 1, 8, 3, 11].contains(r) { sharps += 1 }
            }
        }
        return flats > sharps
    }

    /// Chord as shown on screen (transpose + capo + simplify applied).
    public func displayChord(at beat: Int, preferFlats: Bool? = nil) -> ChordSymbol {
        var c = soundingChord(at: beat).transposed(by: transpose - capo)
        if simplify { c = c.simplified() }
        return c
    }

    public func displayName(at beat: Int) -> String {
        displayChord(at: beat).name(preferFlats: preferFlatsDisplay)
    }

    /// Convert a chord chosen in display domain back to the stored sounding domain.
    public func soundingChord(fromDisplay chord: ChordSymbol) -> ChordSymbol {
        chord.transposed(by: capo - transpose)
    }

    public struct DisplaySegment: Identifiable, Hashable {
        public var id: Int { startBeat }
        public var startBeat: Int
        public var beatCount: Int
        public var chord: ChordSymbol
    }

    /// Merged consecutive display chords.
    public func segments(preferFlats: Bool? = nil) -> [DisplaySegment] {
        let flats = preferFlats ?? preferFlatsDisplay
        guard beatCount > 0 else { return [] }
        var result: [DisplaySegment] = []
        var current = displayChord(at: 0, preferFlats: flats)
        var start = 0
        var count = 1
        for i in 1..<beatCount {
            let c = displayChord(at: i, preferFlats: flats)
            if c == current {
                count += 1
            } else {
                result.append(DisplaySegment(startBeat: start, beatCount: count, chord: current))
                current = c
                start = i
                count = 1
            }
        }
        result.append(DisplaySegment(startBeat: start, beatCount: count, chord: current))
        return result
    }

    /// Segment containing a beat.
    public func segment(atBeat beat: Int, preferFlats: Bool? = nil) -> DisplaySegment? {
        let segs = segments(preferFlats: preferFlats)
        return segs.first { beat >= $0.startBeat && beat < $0.startBeat + $0.beatCount }
    }

    public func nextSegment(afterBeat beat: Int, preferFlats: Bool? = nil) -> DisplaySegment? {
        let segs = segments(preferFlats: preferFlats)
        return segs.first { $0.startBeat > beat }
    }

    public var keyDisplayName: String {
        guard let a = analysis else { return "—" }
        return MusicalKey(root: a.keyRoot + transpose - capo, isMinor: a.keyIsMinor)
            .name(preferFlats: preferFlatsDisplay)
    }

    /// A short unique display title.
    public var displayArtist: String {
        artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? T("Artista desconocido") : artist
    }
}
