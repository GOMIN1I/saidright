import AVFoundation
import Foundation
import SaidrightCore
import TranscribeCpp

/// Speech recognition inside the app: no Python, no helper process. One model stays loaded
/// (about 0.3 GB), so the first dictation after a break is as fast as the next one.
public final class NativeEngine: @unchecked Sendable {
    public struct Result: Equatable, Sendable {
        public var text: String
        /// Catalog language ids found in the text.
        public var languages: [String]
        public var seconds: Double
        /// True when the model had to be loaded for this request.
        public var cold: Bool
    }

    public enum Failure: Error, Equatable, Sendable {
        case modelMissing
        case badAudio
        case memory
        case engine(String)
    }

    /// `speechDetector` is the Silero model in the app bundle. Whisper invents phrases such as
    /// "Thank you." for silence, so it only gets recordings in which the detector hears a voice.
    public init(speechDetector: URL?) {
        self.speechDetector = speechDetector
        Transcribe.disableLogging()
    }

    private let speechDetector: URL?

    /// All model work happens here, one request at a time.
    private let queue = DispatchQueue(label: "saidright.native-engine", qos: .userInitiated)
    // Touched only on `queue`.
    private var session: Session?
    private var loadedPath: String?
    /// Whisper finds its own way through long audio and several languages; the other model gets
    /// pieces and a second look at passed-over speech.
    private var isWhisper = false
    private var detector: VadSession?
    /// Pieces of the recording in progress that are already recognised.
    private var ahead: (path: String, languages: [String], done: Int, texts: [String])?

    /// Loads the model and runs it once on silence, so Metal prepares its programs before the
    /// first dictation.
    public func prepare(model: URL) async throws {
        try await onQueue { try self.load(model); _ = try self.run([Float](repeating: 0, count: SpeechPieces.sampleRate), language: self.isWhisper ? "en" : "ru") }
    }

    public func transcribe(_ url: URL, languages: [String], model: URL, vocabulary: [String] = []) async throws -> Result {
        try await onQueue {
            let started = Date()
            let cold = self.loadedPath != model.path
            try self.load(model)
            let samples = try Self.samples(of: url)
            var texts: [String] = [], begin = 0
            if let ahead = self.ahead, !cold, ahead.path == url.path, ahead.languages == languages, ahead.done <= samples.count { texts = ahead.texts; begin = ahead.done }
            self.ahead = nil
            for piece in SpeechPieces.split(samples, from: begin) { texts.append(try self.recognize(Array(samples[piece]), languages: languages, vocabulary: vocabulary)) }
            let text = texts.filter { !$0.isEmpty }.joined(separator: " ")
            return Result(text: text, languages: Self.languages(in: text, allowed: languages), seconds: Date().timeIntervalSince(started), cold: cold)
        }
    }

    /// While recording: recognises pieces that are already complete, so the stop only leaves the
    /// last one. The cuts are the same as for the finished file. Returns the seconds done.
    @discardableResult
    public func recognizeAhead(_ url: URL, languages: [String], model: URL, vocabulary: [String] = []) async throws -> Double {
        try await onQueue {
            guard self.loadedPath == model.path else { return 0 }
            let samples = GrowingWAV.samples(of: url)
            // Another spoken language chosen in between: what was heard so far starts over.
            var state = (path: url.path, languages: languages, done: 0, texts: [String]())
            if let ahead = self.ahead, ahead.path == url.path, ahead.languages == languages { state = ahead }
            while let end = SpeechPieces.cut(in: samples, from: state.done) {
                state.texts.append(try self.recognize(Array(samples[state.done ..< end]), languages: languages, vocabulary: vocabulary))
                state.done = end
            }
            self.ahead = state
            return Double(state.done) / Double(SpeechPieces.sampleRate)
        }
    }

    /// Frees the model once the current request is finished.
    public func stop() { queue.async { self.unload() } }

    private func unload() { session = nil; detector = nil; loadedPath = nil; ahead = nil }

    /// The Metal backend aborts the process when a model is still loaded while the process exits,
    /// which would look like a crash on every quit. Exit handlers run in reverse order, so one
    /// registered after the first load runs before the backend's own cleanup.
    private static let live = NSHashTable<NativeEngine>.weakObjects()
    private static let liveLock = NSLock()
    private static let registerExit: Void = {
        atexit {
            let engines = NativeEngine.liveLock.withLock { NativeEngine.live.allObjects }
            for engine in engines { engine.queue.sync { engine.unload() } }
        }
    }()

    // MARK: Work on `queue`

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try work()) }
                catch let error as Failure { continuation.resume(throwing: error) }
                catch { continuation.resume(throwing: Failure.engine(String(describing: error))) }
            }
        }
    }

    private func load(_ model: URL) throws {
        if loadedPath == model.path, session != nil { return }
        guard FileManager.default.fileExists(atPath: model.path) else { throw Failure.modelMissing }
        session = nil
        loadedPath = nil
        let loaded = try Model(path: model.path)
        session = try loaded.session()
        isWhisper = loaded.arch == "whisper"
        if isWhisper, detector == nil, let speechDetector { detector = try Model(path: speechDetector.path, options: ModelOptions(backend: .cpu)).vadSession(threads: 1) }
        loadedPath = model.path
        Self.liveLock.withLock { Self.live.add(self) }
        _ = Self.registerExit
    }

    private func run(_ samples: [Float], language: String?, vocabulary: [String] = []) throws -> TranscribeCpp.Transcript {
        guard let session else { throw Failure.modelMissing }
        return try session.run(samples, options: RunOptions(timestamps: isWhisper ? .auto : .token, language: language, vocabulary: vocabulary))
    }

    private func recognize(_ samples: [Float], languages: [String], vocabulary: [String]) throws -> String {
        // Too short to hold a word; the model needs a little sound to work with.
        guard samples.count >= SpeechPieces.sampleRate / 5 else { return "" }
        if isWhisper {
            guard let voice = try voiceRange(in: samples) else { return "" }
            let single = languages.count == 1 ? LanguageCatalog.info(languages[0])?.whisperCode : nil
            return try run(Array(samples[voice]), language: single, vocabulary: vocabulary).text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let language = Self.hint(for: languages)
        let first = try run(samples, language: language)
        let text = first.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard languages.count != 1 else { return text }
        let tokens = first.tokens.map { MissedSpeech.Token(start: Double($0.t0Ms) / 1000, end: Double($0.t1Ms) / 1000, text: $0.text) }
        let padding = 0.15
        var recovered: [(gap: MissedSpeech.Gap, text: String)] = []
        for gap in MissedSpeech.gaps(tokens: tokens, samples: samples) {
            let from = max(0, Int((gap.start - padding) * Double(SpeechPieces.sampleRate))), to = min(samples.count, Int((gap.end + padding) * Double(SpeechPieces.sampleRate)))
            let again = try run(Array(samples[from ..< to]), language: language).text.trimmingCharacters(in: .whitespacesAndNewlines)
            if MissedSpeech.accepts(again, for: gap, among: tokens, whole: text) { recovered.append((gap, again)) }
        }
        return recovered.isEmpty ? text : MissedSpeech.merge(tokens: tokens, recovered: recovered)
    }

    /// From the first to the last moment with a voice, with a little room; nil without a voice.
    private func voiceRange(in samples: [Float]) throws -> Range<Int>? {
        guard let detector else { return samples.indices }
        let segments = try detector.run(samples, options: VadOptions(minSpeechMs: 100)).segments
        guard let first = segments.first, let last = segments.last else { return nil }
        let room = SpeechPieces.sampleRate / 5
        return max(0, Int(first.startSample) - room) ..< min(samples.count, Int(last.endSample) + room)
    }

    /// The Russian setting of this model also understands English and writes English words in
    /// Latin letters, so it is used whenever Russian is one of the languages.
    static func hint(for languages: [String]) -> String? {
        if languages.contains("ru") { return "ru" }
        return languages.count == 1 ? LanguageCatalog.info(languages[0])?.whisperCode : nil
    }

    static func languages(in text: String, allowed: [String]) -> [String] {
        guard !text.isEmpty else { return [] }
        if allowed.count == 1 { return allowed }
        var found: [String] = []
        if allowed.contains("ru"), text.range(of: #"\p{Cyrillic}{2,}"#, options: .regularExpression) != nil { found.append("ru") }
        if let latin = allowed.first(where: { $0 != "ru" }), text.range(of: #"\p{Latin}{2,}"#, options: .regularExpression) != nil { found.append(latin) }
        return found.isEmpty ? Array(allowed.prefix(1)) : found
    }

    private static func samples(of url: URL) throws -> [Float] {
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false) else { throw Failure.badAudio }
        let format = file.processingFormat
        guard format.sampleRate == Double(SpeechPieces.sampleRate), format.channelCount == 1 else { throw Failure.badAudio }
        guard file.length > 0 else { return [] }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else { throw Failure.memory }
        do { try file.read(into: buffer) } catch { throw Failure.badAudio }
        guard let data = buffer.floatChannelData else { throw Failure.badAudio }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
    }
}
