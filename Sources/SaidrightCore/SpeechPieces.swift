import Foundation

/// Decides how a recording is divided for the native engine. Pure arithmetic on 16 kHz mono
/// samples, so the same recording is always divided the same way, whether it is recognised while
/// the person speaks or after the stop.
///
/// The limits come from measurements (eval/results/2026-12-29-native-engine.md): in pieces longer
/// than about 15 s the model can skip a sentence when the voice or the language changes.
public enum SpeechPieces {
    public static let sampleRate = 16_000
    /// A piece never gets longer than this.
    public static let maximum = 15 * sampleRate
    /// A cut is never placed closer than this to the start of a piece.
    public static let minimum = 3 * sampleRate
    /// Silence shorter than this can be inside a word.
    private static let shortestPause = sampleRate / 4
    private static let window = sampleRate / 10
    private static let step = sampleRate / 100

    /// End of the piece that starts at `start`, or nil when what is left fits into one piece.
    /// The cut is in the middle of the longest pause; without a clear pause, in the quietest
    /// tenth of a second, so it still falls between words. Only the samples of this piece are
    /// looked at: audio that arrives later cannot move the cut.
    public static func cut(in samples: [Float], from start: Int) -> Int? {
        guard samples.count - start > maximum else { return nil }
        return longestPause(in: samples, from: start) ?? quietestMoment(in: samples, from: start)
    }

    private static func longestPause(in samples: [Float], from start: Int) -> Int? {
        let frame = MissedSpeech.frame
        let voiced = MissedSpeech.voicedFrames(Array(samples[start ..< start + maximum]))
        var best: (length: Int, middle: Int)?
        var begin: Int?
        for index in minimum / frame ..< voiced.count {
            if voiced[index] {
                if let first = begin, index - first >= (best?.length ?? shortestPause / frame) { best = (index - first, (first + index) / 2) }
                begin = nil
            } else if begin == nil { begin = index }
        }
        return best.map { start + $0.middle * frame }
    }

    private static func quietestMoment(in samples: [Float], from start: Int) -> Int {
        let low = start + minimum, high = start + maximum
        var best = low + window / 2, bestEnergy = Float.greatestFiniteMagnitude
        for position in stride(from: low + window / 2, to: high - window / 2, by: step) {
            var energy: Float = 0
            for i in position - window / 2 ..< position + window / 2 { energy += samples[i] * samples[i] }
            if energy < bestEnergy { bestEnergy = energy; best = position }
        }
        return best
    }

    /// All pieces of a finished recording.
    public static func split(_ samples: [Float], from start: Int = 0) -> [Range<Int>] {
        var pieces: [Range<Int>] = []
        var begin = start
        while let end = cut(in: samples, from: begin) {
            pieces.append(begin ..< end)
            begin = end
        }
        if begin < samples.count { pieces.append(begin ..< samples.count) }
        return pieces
    }
}

/// Finds speech the model passed over. When a person switches language in the middle, the model
/// sometimes stays with one language and leaves a stretch of clear speech without words. Such
/// stretches are recognised once more on their own.
public enum MissedSpeech {
    public struct Token: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var text: String
        public init(start: Double, end: Double, text: String) { self.start = start; self.end = end; self.text = text }
    }

    public struct Gap: Equatable, Sendable {
        public var start: Double
        public var end: Double
    }

    static let frame = 320 // 20 ms
    private static let frameSeconds = 0.02
    /// Shorter stretches without words are ordinary pauses and breaths.
    public static let minimumGap = 0.9

    /// Stretches of at least `minimumGap` seconds that sound like speech and have no words.
    public static func gaps(tokens: [Token], samples: [Float]) -> [Gap] {
        let voiced = voicedFrames(samples)
        guard !voiced.isEmpty else { return [] }
        let duration = Double(samples.count) / Double(SpeechPieces.sampleRate)
        var edges: [Double] = [0]
        for token in tokens { edges.append(token.start); edges.append(token.end) }
        edges.append(duration)
        var result: [Gap] = []
        for i in stride(from: 0, to: edges.count, by: 2) {
            let start = edges[i], end = edges[i + 1]
            guard end - start >= minimumGap else { continue }
            let from = min(voiced.count, Int(start / frameSeconds)), to = min(voiced.count, Int(end / frameSeconds))
            guard from < to else { continue }
            let speech = Double(voiced[from ..< to].lazy.filter { $0 }.count) * frameSeconds
            if speech >= minimumGap * 0.6 { result.append(Gap(start: start, end: end)) }
        }
        return result
    }

    static func voicedFrames(_ samples: [Float]) -> [Bool] {
        let count = samples.count / frame
        guard count > 0 else { return [] }
        let levels: [Float] = (0 ..< count).map { index in
            var sum: Float = 0
            for i in index * frame ..< (index + 1) * frame { sum += samples[i] * samples[i] }
            return (sum / Float(frame)).squareRoot()
        }
        let sorted = levels.sorted()
        let loud = sorted[min(count - 1, count * 95 / 100)]
        // Three times the background, but never above half of the voice: with hardly any pauses
        // the quiet tenth is speech too.
        let threshold = min(max(sorted[count / 10] * 3, loud * 0.06), loud * 0.5)
        return levels.map { $0 > threshold }
    }

    /// True when most letters are Latin.
    static func isLatin(_ text: String) -> Bool {
        var latin = 0, cyrillic = 0
        for scalar in text.lowercased().unicodeScalars {
            if ("a" ... "z").contains(scalar) { latin += 1 }
            if ("а" ... "я").contains(scalar) { cyrillic += 1 }
        }
        return latin > cyrillic
    }

    /// Whether the second reading of a gap belongs in the text. Only a change of script counts:
    /// a second reading in the same language would mostly repeat neighbouring words.
    public static func accepts(_ recovered: String, for gap: Gap, among tokens: [Token], whole: String) -> Bool {
        guard recovered.contains(where: \.isLetter) else { return false }
        let near = tokens.filter { $0.start >= gap.start - 4 && $0.start <= gap.end + 4 }.map(\.text).joined()
        return isLatin(recovered) != isLatin(near.isEmpty ? whole : near)
    }

    /// Joins the first reading with accepted second readings in the order they were spoken.
    public static func merge(tokens: [Token], recovered: [(gap: Gap, text: String)]) -> String {
        var parts = tokens.enumerated().map { (time: $0.element.start, order: $0.offset, text: $0.element.text) }
        for (index, item) in recovered.enumerated() { parts.append((item.gap.start + 0.001, tokens.count + index, " \(item.text) ")) }
        parts.sort { ($0.time, $0.order) < ($1.time, $1.order) }
        return parts.map { $0.text.replacingOccurrences(of: "▁", with: " ") }.joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
