// Validates explicit language labels and usable timing before lyrics enter the player.
import BitChordCore
import Foundation

enum LyricLanguage: String, CaseIterable {
    case tamil, telugu, kannada, malayalam, hindi, bengali, gujarati, punjabi

    /// Only trust explicit edition labels. The interface language says nothing about the recording.
    static func requested(_ title: String, _ album: String?) -> Self? {
        for field in [title, album ?? ""] {
            let parts = field.lowercased().components(separatedBy: CharacterSet(charactersIn: "()[]"))
            let labels = parts.indices.filter { !$0.isMultiple(of: 2) }.map { parts[$0] }
                + Array(field.lowercased().components(separatedBy: " - ").dropFirst())
            let matches = Set(labels.compactMap { Self(rawValue: $0.kTrimmed) })
            if !matches.isEmpty { return matches.count == 1 ? matches.first : nil }
        }
        return nil
    }

    static func conflicts(_ expected: Self?, _ title: String, _ album: String?) -> Bool {
        guard let expected, let actual = requested(title, album) else { return false }
        return actual != expected
    }

    private static func script(_ value: UInt32) -> Self? {
        switch value {
        case 0x0B80...0x0BFF: .tamil
        case 0x0C00...0x0C7F: .telugu
        case 0x0C80...0x0CFF: .kannada
        case 0x0D00...0x0D7F: .malayalam
        case 0x0900...0x097F: .hindi
        case 0x0980...0x09FF: .bengali
        case 0x0A80...0x0AFF: .gujarati
        case 0x0A00...0x0A7F: .punjabi
        default: nil
        }
    }

    /// Reject only strong contrary script evidence. Keep mixed verses and Latin transliterations.
    func accepts(_ lines: [LyricLine]) -> Bool {
        var counts: [Self: Int] = [:]
        var letters = 0
        for line in lines {
            for scalar in line.text.unicodeScalars where scalar.properties.isAlphabetic {
                letters += 1
                if let script = Self.script(scalar.value) {
                    if script == self { return true }
                    counts[script, default: 0] += 1
                }
            }
        }
        let dominant = counts.values.max() ?? 0
        return dominant < 16 || dominant * 5 < letters * 4
    }
}

enum LyricsValidation {
    static func checked(_ lines: [LyricLine], title: String, album: String?, durationMs: Int) -> [LyricLine]? {
        guard !lines.isEmpty, LyricLanguage.requested(title, album)?.accepts(lines) != false else { return nil }
        let end = durationMs > 0 ? min(durationMs, Int.max - 3_000) + 3_000 : Int.max
        let cleaned: [LyricLine] = lines.compactMap { line in
            if line.isGap { return (0...end).contains(line.timeMs) ? line : nil }
            guard let first = line.words.first else { return line }
            let valid = line.words.allSatisfy { $0.startMs >= 0 && $0.startMs < $0.endMs && $0.endMs <= end }
                && zip(line.words, line.words.dropFirst()).allSatisfy { $0.startMs <= $1.startMs }
                && (line.words.count == 1 || line.words.last?.startMs != first.startMs)
            if valid { return line }
            var copy = line
            copy.words = []
            return copy
        }
        let sung = cleaned.filter { !$0.text.kIsBlank }
        guard let first = sung.first else { return nil }
        func ordered(_ rows: [LyricLine]) -> Bool {
            rows.allSatisfy { (0...end).contains($0.timeMs) }
                && zip(rows, rows.dropFirst()).allSatisfy { $0.timeMs <= $1.timeMs }
        }
        if (sung.count == 1 || sung.last?.timeMs != first.timeMs) && ordered(cleaned) {
            return cleaned
        }
        // A mirror can stamp every line at zero even when its individual words are timed.
        if sung.allSatisfy(\.isWordSynced) {
            let recovered = sung.map { line in
                var copy = line
                copy.timeMs = line.words[0].startMs
                return copy
            }
            if ordered(recovered), recovered.first?.timeMs != recovered.last?.timeMs {
                return recovered.withInstrumentalGaps()
            }
        }
        return sung.map { LyricLine(timeMs: 0, text: $0.text, alignment: $0.alignment) }
    }
}
