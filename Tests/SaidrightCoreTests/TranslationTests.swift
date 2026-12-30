import Foundation
import Testing
@testable import SaidrightCore

@Suite struct TranslationTests {
    let pair = TranslationPair(from: "ru", to: "en")

    @Test func choosingTheOtherLanguageSwaps() {
        #expect(pair.choosing("de", for: .to) == .init(from: "ru", to: "de"))
        #expect(pair.choosing("uk", for: .from) == .init(from: "uk", to: "en"))
        #expect(pair.choosing("en", for: .from) == .init(from: "en", to: "ru"))
        #expect(pair.choosing("ru", for: .to) == .init(from: "en", to: "ru"))
        #expect(pair.swapped.swapped == pair && pair.shortLabel == "RU → EN")
    }

    @Test func firstPairFollowsThePersonsLanguage() {
        #expect(TranslationPair.initial(preferred: ["ru", "en"]) == pair)
        #expect(TranslationPair.initial(preferred: ["en"]) == .init(from: "en", to: "es"))
        #expect(TranslationPair.initial(preferred: ["xx", "uk"]) == .init(from: "uk", to: "en"))
    }

    @Test func listHasEveryLanguageOnceWithTheFrequentOnesOnTop() {
        let all = TranslationLanguages.pinned + TranslationLanguages.others
        #expect(TranslationLanguages.pinned == ["ru", "en", "es", "de", "zh-Hans", "ja"])
        #expect(Set(all).count == all.count && all.count == LanguageCatalog.all.count)
        #expect(all.contains("uk"))
    }

    @Test func untranslatedTextIsNotAccepted() {
        #expect(TextTranslator.isPlausible("See you tomorrow at three.", of: "До завтра в три.", pair: pair))
        #expect(!TextTranslator.isPlausible("До завтра в три.", of: "До завтра в три.", pair: pair))
        #expect(!TextTranslator.isPlausible("", of: "Привет", pair: pair))
        #expect(!TextTranslator.isPlausible("Look here.", of: "Смотри https://example.com/a", pair: pair))
        #expect(TextTranslator.isPlausible("Нажми Save в GitHub.", of: "Press Save in GitHub.", pair: pair.swapped))
        #expect(TextTranslator.isPlausible("ありがとう", of: "Спасибо", pair: .init(from: "ru", to: "ja")))
        #expect(TextTranslator.isPlausible("42", of: "42", pair: pair))
    }

    @Test func settingsFromOlderVersionsGetTheNewShortcut() {
        let old = AppSettings.decode(Data(#"{"hotkeys":{"tipKeyCode":37}}"#.utf8))
        #expect(old.hotkeys.translateKeyCode == 17 && old.hotkeys.translateEnabled && old.translation.pair == nil)
    }

    private func snapshot(_ translation: TranslationPair?) -> SessionSnapshot {
        let mode = Mode(name: "T", symbol: "globe", spokenLanguages: ["ru"], cleanup: .off, learning: .off, output: .keep)
        return SessionSnapshot(mode: mode, trigger: .hotkey, destination: nil, translation: translation)
    }

    @Test func languagesCanChangeOnlyWhileSpeaking() {
        var machine = SessionMachine()
        let first = snapshot(pair)
        let step1 = machine.begin(first)
        #expect(step1)
        let step2 = machine.advance(first.id, to: .recording)
        #expect(step2)
        var mode = first.mode
        mode.spokenLanguages = ["en"]
        let step3 = machine.retarget(mode: mode, translation: pair.swapped)
        #expect(step3)
        #expect(machine.current?.id == first.id && machine.current?.translation == pair.swapped && machine.current?.mode.spokenLanguages == ["en"])
        let step4 = machine.advance(first.id, to: .transcribing)
        #expect(step4)
        let step5 = machine.retarget(mode: mode, translation: pair)
        #expect(!step5)
    }

    @Test func ordinaryDictationNeverTurnsIntoATranslation() {
        var machine = SessionMachine()
        let plain = snapshot(nil)
        let step6 = machine.begin(plain)
        #expect(step6)
        let step7 = machine.retarget(mode: plain.mode, translation: pair)
        #expect(!step7)
        #expect(machine.current?.translation == nil)
    }

    @Test func strayClosingTagsAreRemovedFromAnswers() {
        #expect(EditorPrompt.unwrap("Поехали дальше.\n\n</answer>") == "Поехали дальше.")
        #expect(EditorPrompt.unwrap("Use <b>bold</b>") == "Use <b>bold</b>")
        #expect(EditorPrompt.unwrap("<dictation>\nHi\n</dictation>") == "Hi")
    }

    @Test func longDictationsAreTranslatedInWholeSentences() {
        #expect(TextTranslator.pieces("Коротко.").map(\.text) == ["Коротко."])
        let sentence = "Это одно обычное предложение о том, как прошёл день. "
        let text = String(repeating: sentence, count: 40) + "\nНовый абзац."
        let pieces = TextTranslator.pieces(text)
        #expect(pieces.count == 3 && pieces.allSatisfy { $0.text.count <= 1200 && $0.text.hasSuffix(".") })
        #expect(pieces.map(\.separator) == [" ", "\n", ""])
        #expect(pieces.map { $0.text + $0.separator }.joined() == text.replacingOccurrences(of: " \n", with: "\n"))
    }

    @Test func cutOffOrEmptyAnswersAreNotTranslations() {
        func reply(_ text: String, _ reason: String) -> Data { Data(#"{"choices":[{"finish_reason":"\#(reason)","message":{"content":"\#(text)"}}]}"#.utf8) }
        #expect(TranslationModelPrompt.answer(reply(" Hello. ", "stop")) == "Hello.")
        #expect(TranslationModelPrompt.answer(reply("Hel", "length")) == nil)
        #expect(TranslationModelPrompt.answer(reply("", "stop")) == nil)
        #expect(TranslationModelPrompt.answer(Data("no".utf8)) == nil)
    }
}

@Suite struct TranslationStyleTests {
    let pair = TranslationPair(from: "ru", to: "en")

    private func provider(_ reply: String) -> TextProvider { TextProvider(settings: .openAITest, credential: "k", transport: RoutingTransport(editorText: "x") { _ in reply }) }

    @Test func styleIsKeptAndOldOrUnknownSettingsStillOpen() throws {
        var settings = AppSettings()
        settings.translation.pair = pair
        settings.translation.style = .business
        let data = try JSONEncoder().encode(settings)
        #expect(AppSettings.decode(data).translation == settings.translation)
        let newer = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"business\"", with: "\"poem\"")
        #expect(AppSettings.decode(Data(newer.utf8)).translation.pair == pair)
        #expect(AppSettings.decode(Data(newer.utf8)).translation.style == .asSaid)
        #expect(AppSettings.decode(Data(#"{"translation":{"pair":{"from":"ru","to":"en"}}}"#.utf8)).translation == { var t = TranslationSettings(); t.pair = pair; return t }())
    }

    @Test func everyStyleHasItsOwnInstruction() {
        let all = TranslationStyle.allCases.map { StyledTranslation.system(.init(from: "en", to: "de"), $0) }
        #expect(Set(all).count == 4)
        #expect(all[1].contains("\"du\""))
        #expect(all[2].contains("\"Sie\""))
        #expect(!TranslationStyle.asSaid.needsEditor)
    }

    @Test func businessAnswerIsUsedOnlyWhenNothingIsLost() async throws {
        let text = "Пришлите счёт на 5 000 евро до 14 января."
        #expect(try await StyledTranslation.write(text, pair: pair, style: .business, provider: provider(#"{"text":"Please send the invoice for 5,000 euros by 14 January."}"#)) == "Please send the invoice for 5,000 euros by 14 January.")
        #expect(try await StyledTranslation.write(text, pair: pair, style: .business, provider: provider(#"{"text":"Please send the invoice by 14 January."}"#)) == nil)
        #expect(try await StyledTranslation.write(text, pair: pair, style: .business, provider: provider(#"{"text":"Пришлите счёт на 5000 евро до 14 января."}"#)) == nil)
        #expect(try await StyledTranslation.write("Напиши функцию", pair: pair, style: .casual, provider: provider(#"{"text":"def f():\n    return 1"}"#)) == nil)
    }

    @Test func promptIsATaskWithItsDetails() {
        func json(_ parts: (String, String)...) -> String { #"{"parts":["# + parts.map { #"{"kind":"\#($0.0)","text":"\#($0.1)"}"# }.joined(separator: ",") + "]}" }
        #expect(StyledTranslation.prompt(json(("situation", "Our site loads in eight seconds."), ("task", "Find the causes"), ("condition", "Without buying plugins."), ("condition", "Find the causes of it"))) == "Our site loads in eight seconds. Find the causes.\n\n- Without buying plugins")
        #expect(StyledTranslation.prompt(json(("situation", "Write a function."), ("situation", "It saves the result to a new file"), ("task", "Write a function."))) == "Write a function.\n\n- It saves the result to a new file")
        #expect(StyledTranslation.prompt(json(("situation", "How does a mortgage work?"))) == "How does a mortgage work?")
        #expect(StyledTranslation.prompt(json(("task", "4日間の京都旅行を計画する"), ("condition", "4日間の旅行"), ("condition", "美術館は避ける"))) == "4日間の京都旅行を計画する。\n\n- 美術館は避ける")
        #expect(StyledTranslation.prompt(json(("task", "Build a landing page for a café."), ("task", "Make a landing page."), ("condition", "Include a menu"), ("condition", "Include a map"))) == "Build a landing page for a café.\n\n- Include a menu\n- Include a map")
        #expect(StyledTranslation.prompt(json(("task", "Create a page for a café."), ("task", "Include a menu."), ("task", "Include a map."), ("condition", "No more than one page"))) == "Create a page for a café.\n\n- Include a menu\n- Include a map\n- No more than one page")
        #expect(StyledTranslation.prompt(json(("situation", "Create a landing page for a café."), ("task", "Make a landing page."), ("condition", "Use warm colours"))) == "Create a landing page for a café.\n\n- Use warm colours")
        #expect(StyledTranslation.prompt(json(("situation", "situation: I miss you."), ("task", "task: Come when you can."))) == "I miss you. Come when you can.")
        #expect(StyledTranslation.prompt(#"{"parts":[]}"#) == nil)
    }

    @Test func dictatedListKeepsItsShapeInTranslation() async throws {
        let blocks = try #require(SpokenLayout.parse("Сделай таблицу: имя, цена. Молоко, 90. Хлеб, 50."))
        let words = ["Имя": "name", "Цена": "price", "Молоко": "Milk", "Хлеб": "Bread"]
        let result = await SpokenLayout.mapped(blocks) { $0.map { words[$0] ?? "?" } }
        #expect(result[0].rows == [["name", "price"], ["Milk", "90"], ["Bread", "50"]])
    }
}
