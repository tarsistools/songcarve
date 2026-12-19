import Foundation

// MARK: - Instruments

public enum Instrument: String, CaseIterable, Identifiable, Codable, Sendable {
    case guitar
    case ukulele
    case piano
    case mandolin

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .guitar: return T("Guitarra")
        case .ukulele: return T("Ukelele")
        case .piano: return T("Piano")
        case .mandolin: return T("Mandolina")
        }
    }

    public var symbolName: String {
        switch self {
        case .guitar: return "guitars.fill"
        case .ukulele: return "music.note"
        case .piano: return "pianokeys"
        case .mandolin: return "music.quarternote.3"
        }
    }

    public var isPiano: Bool { self == .piano }

    /// Open-string MIDI pitches from the lowest string (in drawing order, left) to the highest.
    public var openStrings: [Int] {
        switch self {
        case .guitar: return [40, 45, 50, 55, 59, 64]        // E2 A2 D3 G3 B3 E4
        case .ukulele: return [67, 60, 64, 69]                // G4 C4 E4 A4
        case .mandolin: return [55, 62, 69, 76]               // G3 D4 A4 E5
        case .piano: return []
        }
    }

    public var stringLabels: [String] {
        switch self {
        case .guitar: return ["E", "A", "D", "G", "B", "e"]
        case .ukulele: return ["G", "C", "E", "A"]
        case .mandolin: return ["G", "D", "A", "E"]
        case .piano: return []
        }
    }

    public var maxSearchFret: Int {
        switch self {
        case .guitar: return 12
        case .ukulele: return 12
        case .mandolin: return 13
        case .piano: return 0
        }
    }

    /// Whether the lowest-pitched string is a true bass string whose note should be the root or fifth.
    /// (The ukulele's G string is re-entrant/high, so no bass constraint applies.)
    public var enforcesBassRoot: Bool {
        self != .ukulele && self != .piano
    }

    /// How many fret spaces a diagram shows.
    public var fretSpaces: Int {
        switch self {
        case .guitar: return 5
        case .ukulele: return 4
        case .mandolin: return 4
        case .piano: return 0
        }
    }
}

// MARK: - Shape

public struct ChordShape: Hashable, Sendable {
    /// One entry per string (low → high): -1 muted, 0 open, n absolute fret.
    public var frets: [Int]
    /// First fret shown on the diagram (1 for open shapes, >1 for movable shapes).
    public var baseFret: Int
    /// Suggested left-hand finger per string (0 = none).
    public var fingers: [Int]

    public var isMovable: Bool { baseFret > 1 }

    /// Relative fret positions for drawing (nil for muted/open).
    public func relativeFret(at string: Int) -> Int? {
        let f = frets[string]
        if f <= 0 { return nil }
        return f - baseFret + 1
    }

    /// Text tab like "x32010" or "320003".
    public var tabText: String {
        frets.map { f in
            if f < 0 { return "x" }
            if f == 0 { return "0" }
            return String(f)
        }.joined(separator: " ")
    }
}

// MARK: - Shape finder

public enum ChordShapes {

    // MARK: Cache
    private static var cache: [String: ChordShape] = [:]
    private static let lock = NSLock()

    public static func shape(for chord: ChordSymbol, instrument: Instrument) -> ChordShape? {
        guard !instrument.isPiano, let root = chord.root else { return nil }
        let key = "\(instrument.rawValue)-\(root)-\(chord.quality.rawValue)"
        lock.lock()
        if let cached = cache[key] { lock.unlock(); return cached }
        lock.unlock()

        let dictKey = "\(root)-\(chord.quality.rawValue)"
        let found: ChordShape?
        if instrument == .guitar, let frets = guitarShapes[dictKey] {
            found = makeCuratedShape(frets)
        } else if instrument == .ukulele, let frets = ukuleleShapes[dictKey] {
            found = makeCuratedShape(frets)
        } else {
            found = computeShape(root: root, quality: chord.quality, instrument: instrument)
        }
        lock.lock()
        cache[key] = found
        lock.unlock()
        return found
    }

    /// Classic open / barre shapes for guitar (frets low E → high e; -1 = muted).
    /// Key format: "rootPC-quality" (root pitch class 0...11, quality rawValue).
    private static let guitarShapes: [String: [Int]] = [
        // Major
        "0-": [-1, 3, 2, 0, 1, 0], "1-": [-1, 4, 6, 6, 6, 4], "2-": [-1, -1, 0, 2, 3, 2],
        "3-": [-1, 6, 8, 8, 8, 6], "4-": [0, 2, 2, 1, 0, 0], "5-": [1, 3, 3, 2, 1, 1],
        "6-": [2, 4, 4, 3, 2, 2], "7-": [3, 2, 0, 0, 0, 3], "8-": [4, 6, 6, 5, 4, 4],
        "9-": [-1, 0, 2, 2, 2, 0], "10-": [-1, 1, 3, 3, 3, 1], "11-": [-1, 2, 4, 4, 4, 2],
        // Minor
        "0-m": [-1, 3, 5, 5, 4, 3], "1-m": [-1, 4, 6, 6, 5, 4], "2-m": [-1, -1, 0, 2, 3, 1],
        "3-m": [-1, 6, 8, 8, 7, 6], "4-m": [0, 2, 2, 0, 0, 0], "5-m": [1, 3, 3, 1, 1, 1],
        "6-m": [2, 4, 4, 2, 2, 2], "7-m": [3, 5, 5, 3, 3, 3], "8-m": [4, 6, 6, 4, 4, 4],
        "9-m": [-1, 0, 2, 2, 1, 0], "10-m": [-1, 1, 3, 3, 2, 1], "11-m": [-1, 2, 4, 4, 3, 2],
        // Dominant 7
        "0-7": [-1, 3, 2, 3, 1, 0], "1-7": [-1, 4, 6, 4, 6, 4], "2-7": [-1, -1, 0, 2, 1, 2],
        "3-7": [-1, -1, 1, 3, 2, 3], "4-7": [0, 2, 0, 1, 0, 0], "5-7": [1, 3, 1, 2, 1, 1],
        "6-7": [2, 4, 2, 3, 2, 2], "7-7": [3, 2, 0, 0, 0, 1], "8-7": [4, 6, 4, 5, 4, 4],
        "9-7": [-1, 0, 2, 0, 2, 0], "10-7": [-1, 1, 3, 1, 3, 1], "11-7": [-1, 2, 1, 2, 0, 2],
        // Minor 7
        "0-m7": [-1, 3, 5, 3, 4, 3], "1-m7": [-1, 4, 6, 4, 5, 4], "2-m7": [-1, -1, 0, 2, 1, 1],
        "3-m7": [-1, 6, 8, 6, 7, 6], "4-m7": [0, 2, 2, 0, 3, 0], "5-m7": [1, 3, 1, 1, 1, 1],
        "6-m7": [2, 4, 2, 2, 2, 2], "7-m7": [3, 5, 3, 3, 3, 3], "8-m7": [4, 6, 4, 4, 4, 4],
        "9-m7": [-1, 0, 2, 0, 1, 0], "10-m7": [-1, 1, 3, 1, 2, 1], "11-m7": [-1, 2, 4, 2, 3, 2],
        // Major 7
        "0-maj7": [-1, 3, 2, 0, 0, 0], "1-maj7": [-1, 4, 3, 1, 1, 1], "2-maj7": [-1, -1, 0, 2, 2, 2],
        "3-maj7": [-1, 6, 8, 7, 8, 6], "4-maj7": [0, 2, 1, 1, 0, 0], "5-maj7": [-1, -1, 3, 2, 1, 0],
        "6-maj7": [2, -1, 3, 3, 2, 1], "7-maj7": [3, 2, 0, 0, 0, 2], "8-maj7": [-1, -1, 6, 5, 4, 3],
        "9-maj7": [-1, 0, 2, 1, 2, 0], "10-maj7": [-1, 1, 3, 2, 3, 1], "11-maj7": [-1, 2, 4, 3, 4, 2],
        // Sus4
        "0-sus4": [-1, 3, 3, 0, 1, 1], "1-sus4": [-1, 4, 6, 6, 7, 4], "2-sus4": [-1, -1, 0, 2, 3, 3],
        "3-sus4": [-1, -1, 1, 3, 4, 4], "4-sus4": [0, 2, 2, 2, 0, 0], "5-sus4": [1, 3, 3, 3, 1, 1],
        "6-sus4": [2, 4, 4, 4, 2, 2], "7-sus4": [3, 3, 0, 0, 1, 3], "8-sus4": [4, 6, 6, 6, 4, 4],
        "9-sus4": [-1, 0, 2, 2, 3, 0], "10-sus4": [-1, 1, 3, 3, 4, 1], "11-sus4": [-1, 2, 4, 4, 5, 2],
        // Sus2
        "0-sus2": [-1, 3, 0, 0, 3, 3], "1-sus2": [-1, 4, 6, 6, 4, 4], "2-sus2": [-1, -1, 0, 2, 3, 0],
        "3-sus2": [-1, -1, 1, 3, 4, 1], "4-sus2": [0, 2, 4, 4, 0, 0], "5-sus2": [1, 3, 3, 0, 1, 1],
        "6-sus2": [2, 4, 4, 1, 2, 2], "7-sus2": [3, 0, 0, 0, 3, 3], "9-sus2": [-1, 0, 2, 2, 0, 0],
        "10-sus2": [-1, 1, 3, 3, 1, 1], "11-sus2": [-1, 2, 4, 4, 2, 2],
        // Power chords
        "0-5": [-1, 3, 5, 5, -1, -1], "1-5": [-1, 4, 6, 6, -1, -1], "2-5": [-1, -1, 0, 2, 3, -1],
        "3-5": [-1, 6, 8, 8, -1, -1], "4-5": [0, 2, 2, -1, -1, -1], "5-5": [1, 3, 3, -1, -1, -1],
        "6-5": [2, 4, 4, -1, -1, -1], "7-5": [3, 5, 5, -1, -1, -1], "8-5": [4, 6, 6, -1, -1, -1],
        "9-5": [-1, 0, 2, 2, -1, -1], "10-5": [-1, 1, 3, 3, -1, -1], "11-5": [-1, 2, 4, 4, -1, -1],
    ]

    /// Classic ukulele shapes (G C E A, re-entrant tuning).
    private static let ukuleleShapes: [String: [Int]] = [
        // Major
        "0-": [0, 0, 0, 3], "1-": [1, 1, 1, 4], "2-": [2, 2, 2, 0], "3-": [0, 3, 3, 1],
        "4-": [4, 4, 4, 2], "5-": [2, 0, 1, 0], "6-": [3, 1, 2, 1], "7-": [0, 2, 3, 2],
        "8-": [1, 3, 4, 3], "9-": [2, 1, 0, 0], "10-": [3, 2, 1, 1], "11-": [4, 3, 2, 2],
        // Minor
        "0-m": [0, 3, 3, 3], "1-m": [1, 4, 4, 4], "2-m": [2, 2, 1, 0], "3-m": [3, 3, 2, 1],
        "4-m": [0, 4, 3, 2], "5-m": [1, 0, 1, 3], "6-m": [2, 1, 2, 0], "7-m": [0, 2, 3, 1],
        "8-m": [1, 3, 4, 2], "9-m": [2, 0, 0, 0], "10-m": [3, 1, 1, 1], "11-m": [4, 2, 2, 2],
        // Dominant 7
        "0-7": [0, 0, 0, 1], "1-7": [1, 1, 1, 2], "2-7": [2, 2, 2, 3], "3-7": [3, 3, 3, 4],
        "4-7": [1, 2, 0, 2], "5-7": [2, 3, 1, 0], "6-7": [3, 4, 2, 4], "7-7": [0, 2, 1, 2],
        "8-7": [1, 3, 2, 3], "9-7": [0, 1, 0, 0], "10-7": [1, 2, 1, 1], "11-7": [2, 3, 2, 2],
        // Minor 7
        "0-m7": [3, 3, 3, 3], "1-m7": [1, 1, 0, 2], "2-m7": [2, 2, 1, 3], "3-m7": [3, 3, 2, 4],
        "4-m7": [0, 2, 0, 2], "5-m7": [1, 3, 1, 3], "6-m7": [2, 4, 2, 4], "7-m7": [0, 2, 1, 1],
        "8-m7": [1, 3, 2, 2], "9-m7": [0, 0, 0, 0], "10-m7": [1, 1, 1, 1], "11-m7": [2, 2, 2, 2],
        // Major 7
        "0-maj7": [0, 0, 0, 2], "1-maj7": [1, 1, 1, 3], "2-maj7": [2, 2, 2, 4], "3-maj7": [3, 3, 3, 5],
        "4-maj7": [1, 3, 0, 2], "5-maj7": [2, 4, 1, 3], "6-maj7": [3, 5, 2, 4], "7-maj7": [0, 2, 2, 2],
        "8-maj7": [1, 3, 3, 3], "9-maj7": [1, 1, 0, 0], "10-maj7": [3, 2, 1, 0], "11-maj7": [4, 3, 2, 1],
        // Sus4
        "0-sus4": [0, 0, 1, 3], "1-sus4": [1, 1, 2, 4], "2-sus4": [0, 2, 3, 0], "3-sus4": [1, 3, 4, 1],
        "4-sus4": [2, 4, 5, 2], "5-sus4": [3, 0, 1, 1], "6-sus4": [4, 1, 2, 2], "7-sus4": [0, 2, 3, 3],
        "9-sus4": [2, 2, 0, 0], "10-sus4": [3, 3, 1, 1], "11-sus4": [4, 4, 2, 2],
        // Sus2
        "0-sus2": [0, 2, 3, 3], "2-sus2": [2, 2, 0, 0], "4-sus2": [4, 4, 2, 2], "7-sus2": [0, 2, 3, 0],
        "9-sus2": [2, 4, 0, 2],
    ]

    private static func makeCuratedShape(_ frets: [Int]) -> ChordShape {
        let base = baseFret(for: frets)
        let fingers = fingerings(frets: frets, baseFret: base, stringCount: frets.count)
        return ChordShape(frets: frets, baseFret: base, fingers: fingers)
    }

    private static func computeShape(root: Int, quality: ChordQuality, instrument: Instrument) -> ChordShape? {
        let tuning = instrument.openStrings
        let stringCount = tuning.count
        let intervals = quality.intervals
        let required = Set(intervals.map { (root + $0) % 12 })
        // For 4-note chords the fifth may be omitted when the voicing is more playable (e.g. C7 = x32310).
        let optionalFifth = intervals.count >= 4
        let fifthPC = (root + 7) % 12
        let strictlyRequired: Set<Int> = optionalFifth ? required.subtracting([fifthPC]) : required
        let rootPC = root
        let fifthRoot = fifthPC

        let maxFret = instrument.maxSearchFret
        let maxMuted = stringCount == 6 ? 3 : 1
        let minSounding = 3
        let maxSpan = 4
        let enforceBass = instrument.enforcesBassRoot

        // Count how many strings can produce each pitch class (for pruning).
        var reachable = [Set<Int>](repeating: [], count: stringCount + 1)
        for i in stride(from: stringCount - 1, through: 0, by: -1) {
            var s = reachable[i + 1]
            for f in 0...maxFret {
                if f > 0 && f > maxSpan + 1 { continue }
                s.insert((tuning[i] + f) % 12)
            }
            reachable[i] = s
        }

        var current = [Int](repeating: -2, count: stringCount) // -2 undecided, -1 muted, 0.. open/fret
        var bestCost = Double.greatestFiniteMagnitude
        var bestFrets: [Int]? = nil

        func evaluate() {
            var pcs: [Int] = []
            var sounding = 0
            var muted = 0
            var positiveFrets: [Int] = []
            var openCount = 0
            var present = Set<Int>()
            for i in 0..<stringCount {
                let f = current[i]
                if f < 0 { muted += 1; continue }
                sounding += 1
                if f == 0 { openCount += 1 } else { positiveFrets.append(f) }
                let pc = (tuning[i] + f) % 12
                if !required.contains(pc) { return }
                present.insert(pc)
                pcs.append(pc)
            }
            guard sounding >= minSounding, muted <= maxMuted else { return }
            guard strictlyRequired.isSubset(of: present) else { return }
            // Bass note must be root or fifth (instruments with a true bass string only).
            if enforceBass {
                guard let bassPC = pcs.first, bassPC == rootPC || bassPC == fifthRoot else { return }
            }
            let minP = positiveFrets.min() ?? 0
            let maxP = positiveFrets.max() ?? 0
            let span = positiveFrets.isEmpty ? 0 : maxP - minP
            guard span <= maxSpan else { return }
            // If the shape has open strings its frets must stay near the nut (playable open chord).
            if openCount > 0 && maxP > 6 { return }

            var cost = 0.0
            for f in current {
                if f < 0 { cost += 1.9 }
                else if f == 0 { cost += 0.15 }
                else {
                    cost += 0.55 + 0.27 * Double(f)
                    if f > 5 { cost += 0.2 * Double(f - 5) }
                }
            }
            cost += 0.9 * Double(span)
            let bassPC = pcs.first ?? rootPC
            if optionalFifth && !present.contains(fifthPC) { cost += 0.45 }
            if enforceBass && bassPC != rootPC { cost += 2.6 }
            if !enforceBass && !pcs.contains(rootPC) { return } // small instruments: the root must be present
            if muted > 0 { cost += 0.35 * Double(muted) }
            // Prefer fuller voicings on guitar.
            if stringCount == 6 && sounding < 5 { cost += 0.45 * Double(6 - sounding - 1) }
            // Reward shapes that use the root in more than one octave (common for open chords).
            if present.contains(rootPC) && pcs.filter({ $0 == rootPC }).count >= 2 { cost -= 0.25 }
            // Slight preference for shapes where all non-bass strings are fretted at/above the bass for movable shapes.
            if openCount == 0 && minP > 1 && bassPC == rootPC { cost -= 0.2 }

            if cost < bestCost - 1e-9 {
                bestCost = cost
                bestFrets = current
            }
        }

        func dfs(_ index: Int) {
            if index == stringCount {
                evaluate()
                return
            }
            // Prune: any strictly required pc that is not present and not reachable from remaining strings.
            var presentNow = Set<Int>()
            var positiveCount = 0
            for i in 0..<index {
                let f = current[i]
                if f >= 0 {
                    presentNow.insert((tuning[i] + f) % 12)
                    if f > 0 { positiveCount += 1 }
                }
            }
            let remainingReach = reachable[index]
            for pc in strictlyRequired where !presentNow.contains(pc) && !remainingReach.contains(pc) {
                return
            }
            // Try frets 0...maxFret, then muted.
            let root = tuning[index] % 12
            // Candidate ordering: open, low frets, higher frets, muted.
            for f in 0...maxFret {
                let pc = (tuning[index] + f) % 12
                if !required.contains(pc) { continue }
                if f > 0 {
                    // Early pruning on span.
                    var lo = f, hi = f
                    for i in 0..<index {
                        let g = current[i]
                        if g > 0 { lo = min(lo, g); hi = max(hi, g) }
                        if g == 0 && f > 6 { return } // open shape with high frets: skip frets > 6 entirely
                    }
                    if hi - lo > maxSpan { continue }
                    if f > 6 && (0..<index).contains(where: { current[$0] == 0 }) { continue }
                }
                current[index] = f
                dfs(index + 1)
            }
            // Muted option (only when allowed and not leaving too few strings).
            let mutedSoFar = (0..<index).filter { current[$0] < 0 }.count
            if mutedSoFar < maxMuted && (stringCount - index - 1) >= 1 {
                current[index] = -1
                dfs(index + 1)
            }
            current[index] = -2
            _ = root
        }

        dfs(0)
        guard let frets = bestFrets else { return nil }
        let base = baseFret(for: frets)
        let fingers = fingerings(frets: frets, baseFret: base, stringCount: stringCount)
        return ChordShape(frets: frets, baseFret: base, fingers: fingers)
    }

    private static func baseFret(for frets: [Int]) -> Int {
        let positive = frets.filter { $0 > 0 }
        guard let minF = positive.min(), !frets.contains(0), minF > 1 else { return 1 }
        // Movable shape: show starting at the lowest fretted note, unless that leaves the higher frets off the diagram.
        let maxF = positive.max() ?? minF
        let spaces = 5
        if maxF - minF + 1 <= spaces { return minF }
        return max(minF, maxF - spaces + 1)
    }

    private static func fingerings(frets: [Int], baseFret: Int, stringCount: Int) -> [Int] {
        var fingers = [Int](repeating: 0, count: frets.count)
        let positive = frets.filter { $0 > 0 }
        guard let minF = positive.min() else { return fingers }
        let distinct = Array(Set(positive)).sorted()
        let noOpen = !frets.contains(0)

        // Barre shape: index finger covers the lowest fret across the strings that share it.
        if noOpen && baseFret > 1 && distinct.count <= 4 && distinct.count >= 2 {
            let barreStrings = frets.indices.filter { frets[$0] == minF }
            for i in barreStrings { fingers[i] = 1 }
            var nextFinger = 2
            for fret in distinct where fret != minF {
                let strings = frets.indices.filter { frets[$0] == fret }
                let finger = min(nextFinger, 4)
                for i in strings { if fingers[i] == 0 { fingers[i] = finger } }
                nextFinger += 1
            }
            return fingers
        }
        // Open chords: assign fingers fret by fret (ascending); strings sharing a fret use the same
        // finger only when they are adjacent (a small barre), otherwise they get consecutive fingers.
        var nextFinger = 1
        for fret in distinct {
            let strings = frets.indices.filter { frets[$0] == fret }
            var groups: [[Int]] = []
            for s in strings {
                if let last = groups.last?.last, s == last + 1 {
                    groups[groups.count - 1].append(s)
                } else {
                    groups.append([s])
                }
            }
            for group in groups {
                let finger = min(nextFinger, 4)
                for s in group { fingers[s] = finger }
                nextFinger += 1
            }
        }
        _ = stringCount
        return fingers
    }
}

// MARK: - Piano

public struct PianoKey: Identifiable, Hashable, Sendable {
    public let midi: Int
    public let isBlack: Bool
    public let isHighlighted: Bool
    public let isRoot: Bool
    public let noteName: String
    public var id: Int { midi }
}

public extension ChordSymbol {
    /// Notes shown on the piano diagram for a chord (root around C3, ascending).
    func pianoNotes() -> [Int] {
        guard let r = root else { return [] }
        let base = 48 + r // C3..B3
        return quality.intervals.map { base + $0 }
    }

    /// Formula text such as "1 · 3 · 5" or "1 · ♭3 · 5 · ♭7".
    var formulaText: String {
        guard root != nil else { return "—" }
        switch quality {
        case .major: return "1 · 3 · 5"
        case .minor: return "1 · ♭3 · 5"
        case .dominant7: return "1 · 3 · 5 · ♭7"
        case .minor7: return "1 · ♭3 · 5 · ♭7"
        case .major7: return "1 · 3 · 5 · 7"
        case .sus4: return "1 · 4 · 5"
        case .sus2: return "1 · 2 · 5"
        case .diminished: return "1 · ♭3 · ♭5"
        case .power: return "1 · 5"
        }
    }
}

public enum PianoLayout {
    /// Keyboard range C3...B5 (three octaves) as keys with highlight state.
    public static func keys(for chord: ChordSymbol) -> [PianoKey] {
        let notes = Set(chord.pianoNotes())
        let rootPC = chord.root
        var result: [PianoKey] = []
        for midi in 48...83 {
            let pc = midi % 12
            let isBlack = [1, 3, 6, 8, 10].contains(pc)
            let name = ChordSymbol.sharpNames[pc]
            result.append(PianoKey(midi: midi, isBlack: isBlack, isHighlighted: notes.contains(midi),
                                   isRoot: notes.contains(midi) && pc == rootPC, noteName: name))
        }
        return result
    }
}
