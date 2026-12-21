import Foundation

// MARK: - Lyrics model

/// One lyric line. `time` is the start time in seconds when the lyrics are synced (LRC); nil for plain text.
public struct LyricLine: Codable, Hashable, Sendable {
    public var time: Double?
    public var text: String

    public init(time: Double? = nil, text: String) {
        self.time = time
        self.text = text
    }
}

/// Lyrics attached to a song, optionally time-synced (LRC).
public struct Lyrics: Codable, Hashable, Sendable {
    public var lines: [LyricLine]
    /// Where these lyrics came from ("LRCLIB", "Suno", "manual"…).
    public var source: String?
    /// Manual timing adjustment in seconds: positive values show each line later.
    public var offset: Double
    /// True when the provider reports an instrumental track (no lyrics).
    public var instrumental: Bool

    public init(lines: [LyricLine], source: String? = nil, offset: Double = 0, instrumental: Bool = false) {
        self.lines = lines
        self.source = source
        self.offset = offset
        self.instrumental = instrumental
    }

    public var isSynced: Bool { lines.contains { $0.time != nil } }

    public var hasText: Bool { lines.contains { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } }

    /// Index of the line that should be highlighted at `time` (seconds in the song timeline).
    /// Returns nil before the first timestamp or for unsynced lyrics.
    public func lineIndex(at time: Double) -> Int? {
        guard isSynced, !lines.isEmpty else { return nil }
        var lo = 0
        var hi = lines.count - 1
        var answer: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if let t = lines[mid].time, t + offset <= time + 0.0001 {
                answer = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return answer
    }

    /// Index of the first timed line, if any.
    public var firstSyncedIndex: Int? {
        lines.firstIndex { $0.time != nil }
    }

    /// Editable LRC representation (timestamps when present, plain lines otherwise).
    public var editableText: String {
        var out: [String] = []
        for line in lines {
            if let t = line.time {
                out.append("[\(Lyrics.formatTimestamp(t))] \(line.text)")
            } else {
                out.append(line.text)
            }
        }
        return out.joined(separator: "\n")
    }

    /// Parses either synchronized LRC text or plain lyrics.
    public static func parse(_ raw: String, source: String? = nil, instrumental: Bool = false) -> Lyrics {
        let parsed = parseLRC(raw, source: source)
        if parsed.isSynced { return parsed }
        return plain(raw, source: source, instrumental: instrumental)
    }

    /// Plain, unsynced lyrics: one line per non-empty text line.
    public static func plain(_ raw: String, source: String? = nil, instrumental: Bool = false) -> Lyrics {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = cleaned
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { LyricLine(time: nil, text: $0) }
        return Lyrics(lines: lines, source: source, instrumental: instrumental)
    }

    /// Parses LRC text (`[mm:ss.xx] line`). Returns an empty/unsynced Lyrics when no timestamps are found.
    public static func parseLRC(_ raw: String, source: String? = nil) -> Lyrics {
        let timestamp = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
        let wordTag = try! NSRegularExpression(pattern: #"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>"#)
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var collected: [(time: Double, order: Int, text: String)] = []
        var order = 0
        for rawLine in normalized.components(separatedBy: "\n") {
            let ns = rawLine as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            let matches = timestamp.matches(in: rawLine, range: fullRange)
            guard !matches.isEmpty else { continue }
            var text = rawLine
            for match in matches.reversed() {
                if let range = Range(match.range, in: text) {
                    text.removeSubrange(range)
                }
            }
            text = wordTag.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
            text = text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for match in matches {
                let m = rawLine as NSString
                let minStr = m.substring(with: match.range(at: 1))
                let secStr = m.substring(with: match.range(at: 2))
                let fracRange = match.range(at: 3)
                let minutes = Double(minStr) ?? 0
                let seconds = Double(secStr) ?? 0
                var fraction = 0.0
                if fracRange.location != NSNotFound {
                    let frac = m.substring(with: fracRange)
                    if let value = Double(frac) {
                        fraction = value / pow(10.0, Double(frac.count))
                    }
                }
                let time = minutes * 60.0 + seconds + fraction
                collected.append((time, order, text))
                order += 1
            }
        }
        guard !collected.isEmpty else { return Lyrics(lines: [], source: source) }
        collected.sort { a, b in
            if abs(a.time - b.time) > 0.0005 { return a.time < b.time }
            return a.order < b.order
        }
        let lines = collected.map { LyricLine(time: max(0, $0.time), text: $0.text) }
        return Lyrics(lines: lines, source: source)
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let totalMinutes = Int(clamped) / 60
        let secs = clamped - Double(totalMinutes * 60)
        let whole = Int(secs)
        let hundredths = Int(((secs - Double(whole)) * 100.0).rounded())
        var finalMinutes = totalMinutes
        var finalSeconds = whole
        var finalHundredths = hundredths
        if finalHundredths >= 100 {
            finalHundredths = 0
            finalSeconds += 1
        }
        if finalSeconds >= 60 {
            finalSeconds -= 60
            finalMinutes += 1
        }
        return String(format: "%02d:%02d.%02d", finalMinutes, finalSeconds, finalHundredths)
    }
}
