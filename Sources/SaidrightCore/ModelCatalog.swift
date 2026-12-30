import Foundation

/// Speech recognition models Saidright can actually run. Every entry here is installable and
/// usable in this build; candidates that need more work live in docs/MODELS_AND_LICENSES.md.
public struct SpeechModel: Identifiable, Equatable, Sendable {
    public enum Engine: String, Sendable { case native, whisperMLX, parakeetMLX, appleOnDevice }

    public var id: String
    public var engine: Engine
    /// Hugging Face repository and pinned revision (Whisper only).
    public var repo: String?
    public var revision: String?
    /// Folder under Saidright/Models.
    public var folder: String?
    /// The one file of a native model and its published SHA-256.
    public var file: String? = nil
    public var sha256: String? = nil
    /// Download size from the repository metadata at the pinned revision.
    public var downloadBytes: Int64
    /// Rough working memory while loaded. An estimate, labelled as such in the UI.
    public var memoryEstimateBytes: Int64
    /// 1 (lowest) … 3 (highest); relative to the other entries, not a benchmark.
    public var quality: Int
    public var speed: Int
    /// Mixed-language dictation (e.g. Russian with English terms) in one recording.
    public var handlesMixedLanguages: Bool
    /// Verified on this project's synthetic RU/EN/DE/ZH set.
    public var testedHere: Bool
    /// Catalog language ids the model supports; nil = Whisper's broad set.
    public var languages: [String]? = nil
}

/// How well Parakeet suits a mode's spoken languages.
public enum ModelFit: Equatable, Sendable {
    /// One supported language: the best case.
    case good
    /// Several supported languages: fine when a recording stays in one of them; a switch
    /// inside one recording can be dropped or transliterated (measured, see docs).
    case switchesRisky
    /// A language it does not support, or detection left open.
    case unsupported([String])
}

public enum ModelCatalog {
    /// GigaAM Multilingual v2 (ai-sage, MIT), 4-bit. In this conversion the Russian setting is the
    /// model's own Russian-English mix, which keeps English words in Latin letters.
    public static let gigaam = SpeechModel(
        id: "gigaam-multilingual-v2", engine: .native,
        repo: "egorsok/gigaam-multilingual-v2-ruen-e2e-rnnt-gguf", revision: "fef088b3ab4c5195f60d20fd4341e9a6bd616aac", folder: "gigaam-multilingual-v2",
        file: "gigaam-multilingual-v2-ruen-e2e-rnnt-Q4_K_M.gguf", sha256: "29146589bb576b6e813dd2a68c38bfd98d81d92138020178169f7ff4a55bb425",
        downloadBytes: 465_101_952, memoryEstimateBytes: 700_000_000, quality: 3, speed: 3, handlesMixedLanguages: true, testedHere: true,
        languages: ["ru", "en", "de", "es", "fr", "it", "pt", "pl"])

    /// Whisper large-v3-turbo (OpenAI, MIT), 5-bit, in the same engine: for every language the
    /// model above does not know.
    public static let whisperNative = SpeechModel(
        id: "whisper-large-v3-turbo-native", engine: .native,
        repo: "handy-computer/whisper-large-v3-turbo-gguf", revision: "18ada752005f5fddef499256f9a458d0b37a203a", folder: "whisper-large-v3-turbo-native",
        file: "whisper-large-v3-turbo-Q5_K_M.gguf", sha256: "06fc9923c09fb3ae878ea12c34d1be3ed18fad039ab14b4b045c7b6c40af56b2",
        downloadBytes: 619_628_096, memoryEstimateBytes: 850_000_000, quality: 3, speed: 2, handlesMixedLanguages: true, testedHere: true)

    /// The native model for the languages of a mode. Open detection needs the broad one.
    public static func nativeModel(spokenLanguages: [String]) -> SpeechModel {
        !spokenLanguages.isEmpty && Set(spokenLanguages).isSubset(of: gigaam.languages ?? []) ? gigaam : whisperNative
    }

    public static let whisperTurbo = SpeechModel(
        id: "whisper-large-v3-turbo", engine: .whisperMLX,
        repo: "mlx-community/whisper-large-v3-turbo", revision: "a4aaeec0636e6fef84abdcbe3544cb2bf7e9f6fb", folder: "whisper-large-v3-turbo",
        downloadBytes: 1_614_000_000, memoryEstimateBytes: 2_200_000_000, quality: 3, speed: 2, handlesMixedLanguages: true, testedHere: true)

    public static let whisperSmall = SpeechModel(
        id: "whisper-small", engine: .whisperMLX,
        repo: "mlx-community/whisper-small-mlx", revision: "45f3915923c7a79a5a5b5a7d909d39aeb0e5630e", folder: "whisper-small",
        downloadBytes: 481_000_000, memoryEstimateBytes: 900_000_000, quality: 1, speed: 3, handlesMixedLanguages: true, testedHere: false)

    /// NVIDIA Parakeet TDT 0.6B v3 (CC-BY-4.0), MLX conversion. Languages from the official model card.
    public static let parakeet = SpeechModel(
        id: "parakeet-tdt-0.6b-v3", engine: .parakeetMLX,
        repo: "mlx-community/parakeet-tdt-0.6b-v3", revision: "ed2b7e8c15f9aaa0b5772e2efb986255eaef7e15", folder: "parakeet-tdt-0.6b-v3",
        downloadBytes: 2_508_000_000, memoryEstimateBytes: 1_200_000_000, quality: 3, speed: 3, handlesMixedLanguages: false, testedHere: true,
        languages: ["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it", "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"])

    public static let appleSpeech = SpeechModel(
        id: "apple-on-device", engine: .appleOnDevice, repo: nil, revision: nil, folder: nil,
        downloadBytes: 0, memoryEstimateBytes: 0, quality: 2, speed: 3, handlesMixedLanguages: false, testedHere: true)

    public static let all = [gigaam, whisperNative, whisperTurbo, parakeet, whisperSmall, appleSpeech]
    public static var native: [SpeechModel] { all.filter { $0.engine == .native } }
    public static var whisper: [SpeechModel] { all.filter { $0.engine == .whisperMLX } }

    public static func model(_ id: String) -> SpeechModel? { all.first { $0.id == id } }

    public static func parakeetFit(spokenLanguages: [String]) -> ModelFit {
        let supported = Set(parakeet.languages ?? [])
        let missing = spokenLanguages.filter { !supported.contains($0) }
        if spokenLanguages.isEmpty { return .unsupported([]) }
        if !missing.isEmpty { return .unsupported(missing) }
        return spokenLanguages.count == 1 ? .good : .switchesRisky
    }

    /// The Whisper model to suggest for a Mac and the languages a person speaks.
    /// Mixed or non-English dictation needs the large model; the small one is offered for
    /// English-only use on Macs with little memory, where it loads faster and leaves room.
    public static func recommendedWhisper(spokenLanguages: [String], physicalMemory: UInt64) -> SpeechModel {
        let englishOnly = spokenLanguages == ["en"]
        let lowMemory = physicalMemory < 12 * 1_073_741_824
        return englishOnly && lowMemory ? whisperSmall : whisperTurbo
    }
}
