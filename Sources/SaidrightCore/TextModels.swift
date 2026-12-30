import Foundation

/// A language model Saidright runs itself, in the helper program inside the app bundle
/// (llama.cpp). No other software is needed and the text stays on the Mac.
public struct LocalModel: Identifiable, Equatable, Sendable {
    public var id: String
    /// Shown as it is, not translated.
    public var name: String
    public var repo: String
    public var revision: String
    public var file: String
    public var sha256: String
    public var downloadBytes: Int64
    /// While in use: working memory plus the model file, which macOS can drop again.
    public var memoryEstimateBytes: Int64
    /// Room for prompt, text and answer together, in tokens.
    public var contextSize: Int

    public var url: URL { URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(file)")! }
}

public enum LocalModelCatalog {
    /// Hy-MT3 1.8B (Tencent, Apache-2.0): a model made only for translation. On the same
    /// sentences closer to the reference than Apple's translation and an 8B general model, and
    /// faster than both (eval/results/2026-12-29-translation.md).
    public static let translation = LocalModel(
        id: "hy-mt3-1.8b", name: "Hy-MT3", repo: "tencent/Hy-MT3-1.8B-GGUF", revision: "02969629feae5b30a9c084179517a5de188f8862",
        file: "Hy-MT3-1.8B-Q4_K_M.gguf", sha256: "bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942",
        downloadBytes: 1_348_432_160, memoryEstimateBytes: 1_700_000_000, contextSize: 4096)

    /// Gemma 4 E2B (Google, Apache-2.0): corrects dictated text and writes the language tips. Of
    /// the models small enough for a Mac with 8 GB it left correct text alone most reliably
    /// (eval/results/2026-12-29-editing-model.md).
    public static let editing = LocalModel(
        id: "gemma-4-e2b", name: "Gemma 4", repo: "unsloth/gemma-4-E2B-it-qat-GGUF", revision: "66a399f68ddd113b06dff02fca9523e55465d11d",
        file: "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf", sha256: "e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889",
        downloadBytes: 2_620_370_976, memoryEstimateBytes: 2_950_000_000, contextSize: 8192)
}

/// Request and answer of the translation model, which was trained on this wording and takes no
/// system prompt.
public enum TranslationModelPrompt {
    public static func body(_ text: String, pair: TranslationPair) -> [String: Any] {
        let to = LanguageCatalog.englishName(pair.to)
        let prompt = "Translate the following text into \(to). Note that you should only output the translated result without any additional explanation:\n\n\(text)"
        return ["messages": [["role": "user", "content": prompt]], "temperature": 0, "repeat_penalty": 1.05, "max_tokens": max(256, text.count * 3 + 200)]
    }

    public static func answer(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choice = (root["choices"] as? [[String: Any]])?.first, choice["finish_reason"] as? String != "length",
              let content = (choice["message"] as? [String: Any])?["content"] as? String else { return nil }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
