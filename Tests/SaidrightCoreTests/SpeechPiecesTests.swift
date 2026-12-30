import Foundation
import Testing
@testable import SaidrightCore

@Suite struct SpeechPiecesTests {
    /// A tone for speech, silence for pauses; seconds.
    private func audio(_ parts: [(voiced: Bool, seconds: Double)]) -> [Float] {
        parts.flatMap { part in (0 ..< Int(part.seconds * 16_000)).map { part.voiced ? sin(Float($0) * 0.1) * 0.3 : 0 } }
    }

    @Test func shortRecordingsStayWhole() {
        #expect(SpeechPieces.split(audio([(true, 14.9)])) == [0 ..< Int(14.9 * 16_000)])
        #expect(SpeechPieces.split([]).isEmpty)
    }

    @Test func cutsInTheLongestPause() throws {
        let samples = audio([(true, 6), (false, 0.8), (true, 5), (false, 0.3), (true, 8)])
        let cut = try #require(SpeechPieces.cut(in: samples, from: 0))
        #expect(abs(Double(cut) / 16_000 - 6.4) < 0.05)
    }

    @Test func piecesCoverEverythingAndStayShort() {
        let samples = audio((0 ..< 12).flatMap { _ in [(true, 4.3), (false, 0.4)] })
        let pieces = SpeechPieces.split(samples)
        #expect(pieces.first?.lowerBound == 0 && pieces.last?.upperBound == samples.count)
        for (a, b) in zip(pieces, pieces.dropFirst()) { #expect(a.upperBound == b.lowerBound) }
        #expect(pieces.allSatisfy { $0.count <= SpeechPieces.maximum })
    }

    @Test func speechWithoutPausesIsStillDivided() {
        let samples = audio([(true, 40)])
        #expect(SpeechPieces.split(samples).count >= 3)
        #expect(SpeechPieces.split(samples).dropLast().allSatisfy { $0.count >= SpeechPieces.minimum })
    }

    @Test func laterAudioDoesNotMoveACut() throws {
        let samples = audio([(true, 5), (false, 0.5), (true, 7), (false, 0.6), (true, 9), (false, 1), (true, 6)])
        let early = try #require(SpeechPieces.cut(in: Array(samples.prefix(16 * 16_000)), from: 0))
        #expect(early == SpeechPieces.cut(in: samples, from: 0))
    }
}

@Suite struct MissedSpeechTests {
    private typealias Token = MissedSpeech.Token
    private func tone(_ seconds: Double) -> [Float] { (0 ..< Int(seconds * 16_000)).map { sin(Float($0) * 0.1) * 0.3 } }

    @Test func findsSpeechWithoutWords() {
        let samples = tone(3) + [Float](repeating: 0, count: 8_000) + tone(3)
        let tokens = [Token(start: 0.1, end: 2.9, text: "▁Привет")]
        let gaps = MissedSpeech.gaps(tokens: tokens, samples: samples)
        #expect(gaps.count == 1 && gaps[0].start == 2.9)
    }

    @Test func silenceIsNotMissedSpeech() {
        let samples = tone(2) + [Float](repeating: 0, count: 48_000)
        #expect(MissedSpeech.gaps(tokens: [Token(start: 0, end: 1.9, text: "▁да")], samples: samples).isEmpty)
        #expect(MissedSpeech.gaps(tokens: [], samples: []).isEmpty)
    }

    @Test func onlyAChangeOfScriptIsAccepted() {
        let tokens = [Token(start: 0, end: 2, text: "▁Привет")]
        let gap = MissedSpeech.Gap(start: 2, end: 4)
        #expect(MissedSpeech.accepts("push the changes", for: gap, among: tokens, whole: "Привет"))
        #expect(!MissedSpeech.accepts("ещё раз", for: gap, among: tokens, whole: "Привет"))
        #expect(!MissedSpeech.accepts("…", for: gap, among: tokens, whole: "Привет"))
    }

    @Test func mergesInSpokenOrder() {
        let tokens = [Token(start: 0, end: 0.5, text: "▁Я"), Token(start: 0.5, end: 1, text: "▁сде"), Token(start: 1, end: 1.4, text: "лал"), Token(start: 5, end: 5.5, text: "▁вчера.")]
        #expect(MissedSpeech.merge(tokens: tokens, recovered: [(.init(start: 1.4, end: 5), "a new branch")]) == "Я сделал a new branch вчера.")
    }
}

@Suite struct GrowingWAVTests {
    private func wav(_ samples: [Int16], declared: UInt32, extraChunk: Bool = false) -> Data {
        var data = Data("RIFF".utf8)
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        u32(0); data.append(contentsOf: "WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16)
        if extraChunk { data.append(contentsOf: "FLLR".utf8); u32(10); data.append(Data(count: 10)) }
        data.append(contentsOf: "data".utf8); u32(declared)
        samples.forEach { u16(UInt16(bitPattern: $0)) }
        return data
    }

    @Test func readsPastAnUnfinishedHeader() {
        #expect(GrowingWAV.samples(in: wav([0, 16_384, -32_768], declared: 0)) == [0, 0.5, -1])
        #expect(GrowingWAV.samples(in: wav([16_384], declared: 0, extraChunk: true)) == [0.5])
    }

    @Test func ignoresOtherFilesAndHalfSamples() {
        #expect(GrowingWAV.samples(in: Data("not audio".utf8)).isEmpty)
        #expect(GrowingWAV.samples(in: wav([1_000], declared: 0) + Data([7])).count == 1)
    }
}
