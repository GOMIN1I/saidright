import Foundation

/// Clean-up by fixed rules: instant, on this Mac, without a language model. It only removes what
/// is certainly not meant: hesitation sounds, and small words said twice by accident. Anything
/// that needs judgement ("ну", "короче", "very very good") stays.
public enum QuickCleanup {
    /// Sounds, never words. Compared in lower case without punctuation.
    static let hesitations: Set<String> = [
        "э", "ээ", "эээ", "ээээ", "э-э", "э-э-э", "эм", "эмм", "мм", "ммм", "м-м", "м-м-м",
        "uh", "uhh", "um", "umm", "uhm", "erm", "äh", "ähm", "öhm", "euh", "嗯", "呃", "额",
    ]

    /// Small words nobody repeats on purpose. "Да, да", "очень очень" or "no no" are not here.
    static let repeatable: Set<String> = [
        "я", "ты", "мы", "вы", "он", "она", "они", "мне", "в", "во", "на", "с", "со", "к", "по", "за", "из", "от", "для", "и", "а", "но", "что", "чтобы", "как", "если", "когда", "это", "у",
        "i", "you", "we", "they", "he", "she", "the", "a", "an", "to", "of", "in", "on", "for", "with", "and", "but", "if", "is", "are", "my", "your",
        "ich", "du", "wir", "der", "die", "das", "und", "in", "zu", "mit", "für",
    ]

    public static func clean(_ text: String, rules: CleanupRules) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.split(separator: "\n", omittingEmptySubsequences: false).map { line(String($0), rules: rules) }.joined(separator: "\n")
    }

    private static func line(_ text: String, rules: CleanupRules) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var kept: [String] = []
        var capitalizeNext = false
        for original in words {
            var word = original
            let bare = Self.bare(word)
            if rules.removeFillers, hesitations.contains(bare) {
                // A sound that opened a sentence hands its capital to the next word; one that
                // closed a sentence leaves the full stop behind.
                if word.first(where: \.isLetter)?.isUppercase == true { capitalizeNext = true }
                if let mark = word.last, ".?!…".contains(mark), let last = kept.last, let end = last.last, !".?!…".contains(end) {
                    kept[kept.count - 1] = (",;:".contains(end) ? String(last.dropLast()) : last) + String(mark)
                }
                continue
            }
            if capitalizeNext { word = capitalized(word); capitalizeNext = false }
            if rules.removeRepetitions, let last = kept.last, repeatable.contains(bare), Self.bare(last) == bare, last.last.map({ $0.isLetter || $0 == "," }) == true {
                // Keep the first word's capital and the second word's punctuation.
                kept[kept.count - 1] = last.filter { $0 != "," } + word.reversed().prefix { !$0.isLetter }.reversed()
                continue
            }
            kept.append(word)
        }
        return kept.joined(separator: " ")
    }

    /// The light level promises the speaker's own words, but a model asked for punctuation also
    /// "fixes" grammar. This takes only marks, capitals and line breaks from the edit and puts the
    /// spoken words back. Nil when the two texts do not line up word for word.
    static func spokenWords(of raw: String, punctuatedAs edited: String) -> String? {
        func isWord(_ s: Substring) -> Bool { s.contains { $0.isLetter || $0.isNumber } }
        let spoken = raw.split(whereSeparator: \.isWhitespace).filter(isWord)
        var result = "", index = 0, rest = edited[...]
        while !rest.isEmpty {
            let gap = rest.prefix { $0.isWhitespace }
            result += gap
            rest = rest.dropFirst(gap.count)
            let token = rest.prefix { !$0.isWhitespace }
            rest = rest.dropFirst(token.count)
            guard isWord(token) else { result += token; continue }
            guard index < spoken.count else { return nil }
            let source = spoken[index]
            index += 1
            if bare(String(source)) == bare(String(token)) { result += token; continue }
            let edge: (Character) -> Bool = { !$0.isLetter && !$0.isNumber }
            let core = String(source.drop(while: edge).reversed().drop(while: edge).reversed())
            let tail = String(token.reversed().prefix(while: edge).reversed())
            let upper = token.first(where: \.isLetter)?.isUppercase == true
            result += token.prefix(while: edge) + (upper ? capitalized(core) : core) + tail
        }
        return index == spoken.count ? result : nil
    }

    /// Whether the edit has only words that were said (fillers may be missing).
    static func addsNoWords(_ edited: String, to raw: String) -> Bool {
        func parts(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "ё", with: "е").split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let spoken = parts(raw), known = Set(spoken), joined = spoken.joined()
        return parts(edited).allSatisfy { known.contains($0) || $0.contains(where: \.isNumber) || ($0.count >= 4 && joined.contains($0)) }
    }

    /// Puts back what small models like to change without being asked: a dropped "ё", and an
    /// English word of mixed speech written in Cyrillic ("calendar" → "календарь").
    static func keepingSpelling(of raw: String, in edited: String, foreignWords: Bool) -> String {
        let edge: (Character) -> Bool = { !$0.isLetter && !$0.isNumber }
        func core(_ token: Substring) -> Substring {
            let start = token.drop(while: edge)
            return start.dropLast(start.reversed().prefix(while: edge).count)
        }
        func fold(_ word: Substring) -> String { word.lowercased().replacingOccurrences(of: "ё", with: "е") }
        func has(_ word: Substring, _ range: ClosedRange<UInt32>) -> Bool { word.unicodeScalars.contains { range.contains($0.value) } }
        func latin(_ word: Substring) -> Bool { (has(word, 0x41...0x5A) || has(word, 0x61...0x7A)) && !has(word, 0x400...0x4FF) }
        func cyrillic(_ word: Substring) -> Bool { has(word, 0x400...0x4FF) && !has(word, 0x41...0x5A) && !has(word, 0x61...0x7A) }

        let spoken = raw.split(whereSeparator: \.isWhitespace).map(core).filter { !$0.isEmpty }
        let written = edited.split(whereSeparator: \.isWhitespace).map(core).filter { !$0.isEmpty }
        let difference = written.map(fold).difference(from: spoken.map(fold))
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let i, _, _): removed.insert(i)
            case .insert(let i, _, _): inserted.insert(i)
            }
        }
        var replacements: [(Substring, Substring)] = []
        var a = 0, b = 0
        while a < spoken.count || b < written.count {
            let gapA = a, gapB = b
            while removed.contains(a) { a += 1 }
            while inserted.contains(b) { b += 1 }
            if foreignWords, a - gapA == b - gapB {
                for (from, to) in zip(spoken[gapA..<a], written[gapB..<b]) where latin(from) && cyrillic(to) { replacements.append((from, to)) }
            }
            guard a < spoken.count, b < written.count else { break }
            if spoken[a].lowercased().contains("ё"), spoken[a].lowercased() != written[b].lowercased() { replacements.append((spoken[a], written[b])) }
            a += 1; b += 1
        }
        guard !replacements.isEmpty else { return edited }
        // From the end, so earlier positions stay valid. `written` are slices of `edited`.
        var result = edited
        for (from, to) in replacements.reversed() {
            let word = to.first?.isUppercase == true ? capitalized(String(from)) : String(from)
            result.replaceSubrange(to.startIndex..<to.endIndex, with: word)
        }
        return result
    }

    private static func bare(_ word: String) -> String { word.lowercased().trimmingCharacters(in: .punctuationCharacters) }

    private static func capitalized(_ word: String) -> String {
        guard let index = word.firstIndex(where: \.isLetter) else { return word }
        return word[..<index] + word[index].uppercased() + word[word.index(after: index)...]
    }

    /// Whether the recogniser already wrote proper sentences: a capital at the start, a mark at
    /// the end, and enough marks in between for the length.
    static func isPunctuated(_ text: String) -> Bool {
        guard let first = text.first(where: \.isLetter), first.isUppercase || !first.isCased, let last = text.last, ".?!…。？！".contains(last) else { return false }
        let words = text.split(whereSeparator: \.isWhitespace).count
        return words / 25 < text.filter { ".,?!…:;。，？！".contains($0) }.count
    }
}
