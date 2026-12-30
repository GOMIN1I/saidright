import Foundation

/// Result of the editing step. The raw transcript is always kept alongside.
public struct EditResult: Equatable, Sendable {
    /// Text to deliver: the edit when accepted, otherwise the raw transcript.
    public var output: String
    /// The editor's text when an edit was attempted and accepted.
    public var edited: String?
    public var issues: [IntegrityReport.Issue]
    /// Set when an edit was attempted and failed or was rejected; output is then raw.
    public var failure: EditFailure?

    public init(output: String, edited: String?, issues: [IntegrityReport.Issue], failure: EditFailure?) {
        self.output = output
        self.edited = edited
        self.issues = issues
        self.failure = failure
    }
}

public enum EditFailure: Equatable, Sendable {
    case provider(ProviderError)
    case rejected([IntegrityReport.Issue])
}

/// Runs the optional editing step for one session. With cleanup off it never touches the
/// provider, which is what makes "no hidden network call" testable.
public enum TextPipeline {
    public static func edit(raw: String, mode: Mode, flavor: TextFlavor = .markdown, provider: () throws -> TextProvider) async -> EditResult {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode.cleanup.usesEditor, !text.isEmpty else { return EditResult(output: text, edited: nil, issues: [], failure: nil) }
        // Lists, tables and paragraphs asked for by voice follow fixed rules: at once, and the
        // same every time.
        if mode.rules.smartStructure, let blocks = await spokenLayout(text, mode: mode, provider: provider) {
            let rendered = SmartStructure.render(title: "", blocks: blocks, flavor: flavor)
            return EditResult(output: rendered, edited: rendered, issues: [], failure: nil)
        }
        if let instant = instantLightEdit(text, mode: mode) {
            if let tasks = taskList(instant, mode: mode, flavor: flavor) { return EditResult(output: tasks, edited: tasks, issues: [], failure: nil) }
            // The words are final. A model may only arrange them as a list or table, and that
            // answer is checked word for word; without a provider the text simply stays prose.
            guard mode.rules.smartStructure, SmartStructure.worthAsking(instant), let client = try? provider() else {
                return EditResult(output: instant, edited: instant, issues: [], failure: nil)
            }
            let shaped = await structure(instant, raw: text, mode: mode, flavor: flavor, provider: client)
            return EditResult(output: shaped, edited: shaped, issues: [], failure: nil)
        }
        do {
            let client = try provider()
            // Layout is asked for at the same time as the edit, on the transcript itself; the
            // answer is used only if it also fits the edited text (see `structure`).
            // Rewriting lays out lists in the same answer; only the other levels (and requested
            // tables) need the separate layout request.
            let formats = EditorPrompt.editorFormats(mode, text: text)
            let early: Task<String?, Never>? = mode.rules.smartStructure && !formats && client.answersInParallel && SmartStructure.worthAsking(text)
                ? Task { try? await requestLayout(text, mode: mode, provider: client) } : nil
            let answer: String
            do { answer = try await client.complete(system: EditorPrompt.system(for: mode, flavor: flavor, formatsLists: formats), user: EditorPrompt.wrap(text), maxOutputTokens: max(256, text.count * 2 + 200)) } catch { early?.cancel(); throw error }
            // The person's own instructions may ask the light level for more than punctuation.
            let ownRules = !mode.extraInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let edited = ownRules ? EditorPrompt.unwrap(answer) : keepingSpokenWords(EditorPrompt.unwrap(answer), raw: text, level: mode.cleanup)
            let report = IntegrityReport.check(raw: text, edited: edited, level: mode.cleanup)
            if report.reject { early?.cancel(); return EditResult(output: text, edited: nil, issues: report.issues, failure: .rejected(report.issues)) }
            if let tasks = taskList(edited, mode: mode, flavor: flavor) { early?.cancel(); return EditResult(output: tasks, edited: tasks, issues: report.issues, failure: nil) }
            let shaped = mode.rules.smartStructure && !formats ? await structure(edited, raw: text, mode: mode, flavor: flavor, provider: client, early: await early?.value) : edited
            return EditResult(output: shaped, edited: shaped, issues: report.issues, failure: nil)
        } catch let error as ProviderError {
            return EditResult(output: text, edited: nil, issues: [], failure: .provider(error))
        } catch {
            return EditResult(output: text, edited: nil, issues: [], failure: .provider(.network("\(type(of: error))")))
        }
    }

    /// The layout the person asked for, with its sentences corrected as the mode says. Nil when
    /// no layout was asked for, or when it was not understood completely.
    static func spokenLayout(_ text: String, mode: Mode, provider: () throws -> TextProvider) async -> [SmartStructure.Block]? {
        if let blocks = SpokenLayout.parse(text) {
            guard mode.cleanup != .light, let client = try? provider() else { return blocks }
            return await corrected(blocks, mode: mode, provider: client)
        }
        guard SpokenLayout.asksForTable(text), let client = try? provider(),
              let json = try? await client.completeJSON(system: SpokenLayout.modelSystem, user: EditorPrompt.wrap(text), schemaName: "table", schema: SpokenLayout.modelSchema, maxOutputTokens: max(400, text.count * 3 + 300)) else { return nil }
        return SpokenLayout.blocks(fromModel: json, source: text)
    }

    /// A plain list of errands, laid out by rules.
    static func taskList(_ edited: String, mode: Mode, flavor: TextFlavor) -> String? {
        guard mode.rules.smartStructure, let blocks = TaskList.parse(edited) else { return nil }
        return SmartStructure.render(title: "", blocks: blocks, flavor: flavor)
    }

    /// Corrects the sentences inside a layout; short entries and table cells stay as dictated. An
    /// answer that does not pass the usual checks leaves its string alone.
    static func corrected(_ blocks: [SmartStructure.Block], mode: Mode, provider: TextProvider) async -> [SmartStructure.Block] {
        func long(_ s: String) -> Bool { s.split(whereSeparator: \.isWhitespace).count >= 4 }
        let strings = blocks.flatMap { [$0.text] + $0.items }.filter(long)
        guard !strings.isEmpty, let edited = try? await rewriteStrings(strings, system: EditorPrompt.system(for: mode), provider: provider) else { return blocks }
        var fixes: [String: String] = [:]
        for (before, after) in zip(strings, edited) {
            let kept = keepingSpokenWords(after.replacingOccurrences(of: "\n", with: " "), raw: before, level: mode.cleanup)
            if !IntegrityReport.check(raw: before, edited: kept, level: mode.cleanup).reject { fixes[before] = before.last == "." || kept.last != "." ? kept : String(kept.dropLast()) }
        }
        return blocks.map { block in
            var block = block
            block.text = fixes[block.text] ?? block.text
            block.items = block.items.map { fixes[$0] ?? $0 }
            return block
        }
    }

    /// One request for several strings; the answer has exactly as many, in the same order.
    static func rewriteStrings(_ strings: [String], system: String, provider: TextProvider) async throws -> [String] {
        let input = String(data: try JSONSerialization.data(withJSONObject: strings), encoding: .utf8) ?? "[]"
        var list: [String: Any] = ["type": "array", "items": ["type": "string"]]
        // Not every service accepts these in a strict schema; the model in the app does.
        if provider.settings.builtIn { list["minItems"] = strings.count; list["maxItems"] = strings.count }
        let schema: [String: Any] = ["type": "object", "additionalProperties": false, "required": ["strings"], "properties": ["strings": list]]
        let json = try await provider.completeJSON(system: system + "\n\nThe text comes as a JSON array of separate strings that belong together. Do this for every string and return {\"strings\": [...]} with exactly as many strings, in the same order.", user: EditorPrompt.wrap(input), schemaName: "strings", schema: schema, maxOutputTokens: max(300, input.count * 3 + 200))
        guard let data = json.data(using: .utf8), let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let out = object["strings"] as? [String], out.count == strings.count else { throw FeedbackValidator.Failure.malformed }
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// The light level never changes words: a "corrected" one is put back as it was spoken.
    /// The other levels keep the spelling of the words nobody asked to change.
    static func keepingSpokenWords(_ edited: String, raw: String, level: CleanupLevel) -> String {
        if level != .light { return QuickCleanup.keepingSpelling(of: raw, in: edited, foreignWords: level == .correct) }
        guard level == .light, !edited.isEmpty, !QuickCleanup.addsNoWords(edited, to: raw) else { return edited }
        return QuickCleanup.spokenWords(of: raw, punctuatedAs: edited) ?? raw
    }

    /// What the app delivers for an editor's answer; used to score editing models.
    public static func afterChecks(answer: String, raw: String, level: CleanupLevel) -> (text: String, rejected: Bool) {
        let edited = keepingSpokenWords(EditorPrompt.unwrap(answer), raw: raw, level: level)
        return IntegrityReport.check(raw: raw, edited: edited, level: level).reject ? (raw, true) : (edited, false)
    }

    /// Words that need judgement or are spoken commands; with them the light level asks the editor.
    static let lightEditTriggers: Set<String> = [
        "ну", "короче", "типа", "вот", "paragraph", "line", "bullet", "абзац", "строки", "absatz", "换行",
    ]

    /// The light level's result without a language model, or nil when one is needed. Both
    /// recognisers write punctuation and capitals themselves
    /// (eval/results/2026-12-29-native-engine.md), so what is left are fixed rules.
    static func instantLightEdit(_ text: String, mode: Mode) -> String? {
        guard mode.cleanup == .light, mode.extraInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard QuickCleanup.isPunctuated(text) else { return nil }
        let cleaned = QuickCleanup.clean(text, rules: mode.rules)
        let words = cleaned.split(whereSeparator: \.isWhitespace)
        // Long dictations are divided into paragraphs, which takes an understanding of the topic.
        if mode.rules.allowParagraphs && words.count > 80 { return nil }
        if words.contains(where: { lightEditTriggers.contains($0.lowercased().trimmingCharacters(in: .punctuationCharacters)) }) { return nil }
        return cleaned.isEmpty ? text : cleaned
    }

    /// Smart formatting after an accepted edit. Any problem keeps the prose edit.
    /// `early` is a layout answer for the raw transcript, requested in parallel with the edit.
    /// It is used when it passes every check against the edited text (so a word the editor
    /// corrected sends the request again), or when it says "prose" and the edit changed only
    /// punctuation and capitals. Otherwise the layout is asked for the edited text as before.
    static func structure(_ edited: String, raw: String, mode: Mode, flavor: TextFlavor = .markdown, provider: TextProvider, early: String? = nil) async -> String {
        guard SmartStructure.worthAsking(edited) else { return edited }
        if let early {
            if let rendered = layoutResult(early, edited: edited, raw: raw, mode: mode, flavor: flavor), rendered != edited { return rendered }
            if !early.contains("\"structured\""), !SmartStructure.requestsTable(edited), sameWords(raw, edited) { return edited }
        }
        // The model in the app cannot build tables: it took 7 s to fail while the person waited.
        if provider.settings.builtIn, SmartStructure.requestsTable(edited) { return edited }
        // One more try only when the model wanted structure but its answer failed the checks
        // (small local models sometimes drop or repeat a sentence).
        for _ in 0..<(provider.settings.builtIn ? 1 : 2) {
            guard let json = try? await requestLayout(edited, mode: mode, provider: provider) else { return edited }
            if let rendered = layoutResult(json, edited: edited, raw: raw, mode: mode, flavor: flavor) { return rendered }
            // A spoken table request deserves the second try even when the model said "prose".
            guard json.contains("\"structured\"") || SmartStructure.requestsTable(edited) else { return edited }
        }
        return edited
    }

    static func requestLayout(_ text: String, mode: Mode, provider: TextProvider) async throws -> String {
        try await provider.completeJSON(system: SmartStructure.system(allowTitle: mode.cleanup != .light, table: SmartStructure.requestsTable(text)), user: EditorPrompt.wrap(text), schemaName: "layout", schema: SmartStructure.schema, maxOutputTokens: max(400, text.count * 3 + 300))
    }

    /// The rendered layout when it is valid for the edited text, else nil.
    static func layoutResult(_ json: String, edited: String, raw: String, mode: Mode, flavor: TextFlavor = .markdown) -> String? {
        guard let layout = SmartStructure.parse(json, source: edited, allowTitle: mode.cleanup != .light) else { return nil }
        let rendered = SmartStructure.render(title: layout.title, blocks: layout.blocks, flavor: flavor)
        return IntegrityReport.check(raw: raw, edited: rendered, level: mode.cleanup).reject ? edited : rendered
    }

    /// Same words in the same order, ignoring punctuation and capitals.
    static func sameWords(_ a: String, _ b: String) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        return words(a) == words(b)
    }

    public static func feedback(transcript: String, learningLanguage: String, explanationLanguage: String, level: LearningLevel, goal: String?, learner: LearnerLevel = .intermediate, depth: ExplanationDepth = .brief, provider: TextProvider) async throws -> Feedback {
        let analysisLevel: LearningLevel = level == .hint ? .hint : .detailed
        let system = TutorPrompt.system(learningLanguage: learningLanguage, explanationLanguage: explanationLanguage, level: analysisLevel, goal: goal, learner: learner, depth: depth)
        func ask(_ system: String) async throws -> Feedback {
            let json = try await provider.completeJSON(system: system, user: TutorPrompt.wrap(transcript, explanationLanguage: explanationLanguage), schemaName: "language_feedback", schema: TutorPrompt.schema)
            return try FeedbackValidator.parse(json, transcript: transcript, learningLanguage: learningLanguage, explanationLanguage: explanationLanguage, level: analysisLevel)
        }
        let first: Feedback
        do { first = try await ask(system) } catch ProviderError.truncated {
            // Small models occasionally run on inside the JSON; one more try usually ends cleanly.
            first = try await ask(system)
        }
        // Small local models sometimes explain in the learning language. Translating the few
        // explanation strings is a task they do reliably; it runs after the text was delivered,
        // so it never delays insertion. If it fails, the original explanations are kept.
        guard !TutorPrompt.explanationsMatchLanguage(first, explanationLanguage: explanationLanguage) else { return first }
        if let translated = try? await translateExplanations(first, to: explanationLanguage, provider: provider) { return translated }
        return first
    }

    static func translateExplanations(_ feedback: Feedback, to language: String, provider: TextProvider) async throws -> Feedback {
        var strings: [String] = []
        for item in feedback.items { strings += [item.explanation, item.details, item.rule, item.topic] }
        let name = LanguageCatalog.englishName(language)
        let system = """
        Translate every string of the JSON array in the user message into \(name)\(TutorPrompt.nativeHint(language)). Keep quoted words, example phrases and words of the language being learned exactly as they are. Keep the meaning and the friendly, plain tone. Empty strings stay empty. Return {"strings": [...]} with exactly as many strings, in the same order.
        """
        let input = String(data: try JSONSerialization.data(withJSONObject: strings), encoding: .utf8) ?? "[]"
        let schema: [String: Any] = ["type": "object", "additionalProperties": false, "required": ["strings"], "properties": ["strings": ["type": "array", "items": ["type": "string"]]]]
        let json = try await provider.completeJSON(system: system, user: input, schemaName: "translation", schema: schema)
        guard let data = json.data(using: .utf8), let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let out = object["strings"] as? [String], out.count == strings.count else { throw FeedbackValidator.Failure.malformed }
        var result = feedback
        for i in result.items.indices {
            let base = i * 4
            result.items[i].explanation = String(out[base].prefix(600))
            result.items[i].details = String(out[base + 1].prefix(900))
            result.items[i].rule = String(out[base + 2].prefix(300))
            result.items[i].topic = String(out[base + 3].prefix(40))
        }
        guard TutorPrompt.explanationsMatchLanguage(result, explanationLanguage: language) else { throw FeedbackValidator.Failure.malformed }
        return result
    }
}
