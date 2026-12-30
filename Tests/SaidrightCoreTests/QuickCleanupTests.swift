import Foundation
import Testing
@testable import SaidrightCore

@Suite struct QuickCleanupTests {
    private func clean(_ text: String, _ change: (inout CleanupRules) -> Void = { _ in }) -> String {
        var rules = CleanupRules()
        change(&rules)
        return QuickCleanup.clean(text, rules: rules)
    }

    @Test func removesHesitationSounds() {
        #expect(clean("Э-э, давай встретимся завтра.") == "Давай встретимся завтра.")
        #expect(clean("Я думаю, эм, что это готово.") == "Я думаю, что это готово.")
        #expect(clean("Um, can you send it, uh.") == "Can you send it.")
        #expect(clean("Ähm, ich komme später.") == "Ich komme später.")
    }

    @Test func removesOnlyAccidentalRepetitions() {
        #expect(clean("Я я приду в в пять.") == "Я приду в пять.")
        #expect(clean("I, I think the the build is ready.") == "I think the build is ready.")
        for text in ["Да, да, конечно.", "Очень очень хорошо.", "No, no, wait.", "Ну вот, короче, поехали.", "Это он. Он пришёл."] { #expect(clean(text) == text) }
    }

    @Test func respectsTheSwitches() {
        #expect(clean("Эм, я я тут.", { $0.removeFillers = false; $0.removeRepetitions = false }) == "Эм, я я тут.")
    }

    @Test func leavesNumbersLinksAndLinesAlone() {
        let text = "Счёт 25 000 000, см. https://example.com/a-a и user@example.com.\nВторая строка."
        #expect(clean(text) == text)
        #expect(clean("") == "" && clean("эм") == "")
    }

    @Test func recognisesProperSentences() {
        #expect(QuickCleanup.isPunctuated("Привет, как дела?"))
        #expect(QuickCleanup.isPunctuated("我明天上午给你打电话。"))
        #expect(!QuickCleanup.isPunctuated("привет как дела"))
        #expect(!QuickCleanup.isPunctuated("А " + String(repeating: "слово ", count: 60) + "конец."))
    }
}

@Suite struct InstantLightEditTests {
    private struct Asked: Error {}
    private func light() -> Mode {
        var mode = ModePresets.starter(names: [:], spoken: ["ru", "en"])[0]
        mode.cleanup = .light
        return mode
    }

    @Test func punctuatedSpeechNeedsNoModel() async {
        let text = "Сегодня утром мы наконец обновили тот самый старый сервер на работе. Эм, завтра посмотрим, как это работает у всех остальных."
        let result = await TextPipeline.edit(raw: text, mode: light(), provider: { throw Asked() })
        #expect(result.failure == nil)
        #expect(result.output.hasSuffix("Завтра посмотрим, как это работает у всех остальных."))
    }

    @Test func otherCasesStillAskTheEditor() async {
        var instructed = light()
        instructed.extraInstructions = "Use British spelling."
        var correct = light()
        correct.cleanup = .correct
        for (text, mode) in [("привет как дела", light()), ("Ну, короче, поехали.", light()), ("Привет.", instructed), ("Привет.", correct)] {
            let result = await TextPipeline.edit(raw: text, mode: mode, provider: { throw Asked() })
            #expect(result.failure != nil && result.output == text)
        }
    }

    @Test func listsWithoutAProviderStayProse() async {
        let text = "Купи молоко, хлеб, сыр и яйца."
        let result = await TextPipeline.edit(raw: text, mode: light(), provider: { throw Asked() })
        #expect(result.output == text && result.failure == nil)
    }

    @Test func translationIsRejected() {
        let raw = "Я сделал новую ветку and push the changes. Посмотри, пожалуйста."
        #expect(IntegrityReport.check(raw: raw, edited: "Я сделал новую ветку, и push'нул изменения. Посмотри, пожалуйста.", level: .correct).reject)
        #expect(IntegrityReport.check(raw: raw, edited: "I made a new branch and pushed the changes. Please take a look.", level: .rewrite).reject)
        #expect(!IntegrityReport.check(raw: raw, edited: "Я сделал новую ветку and pushed the changes. Посмотри, пожалуйста.", level: .correct).reject)
        #expect(!IntegrityReport.check(raw: "Yesterday I go to the shop", edited: "Yesterday I went to the shop.", level: .correct).reject)
        #expect(!IntegrityReport.check(raw: "Поставь митинг на пятницу", edited: "Поставь meeting на пятницу.", level: .correct).reject)
    }

    @Test func answersAreRejected() {
        let ask = "Write a Python function that returns the two largest numbers from a list"
        #expect(IntegrityReport.check(raw: ask, edited: "def find_two_largest(numbers):\n    return sorted(numbers)[-2:]", level: .rewrite).reject)
        #expect(IntegrityReport.check(raw: "Какая столица у Франции и сколько там людей", edited: "Париж является главным городом, население около двух миллионов.", level: .correct).reject)
        for (raw, edited) in [
            ("My mom are a super girl and she like cooking", "My mom is a super girl and she likes cooking."),
            ("Открой файл main test и поправь функцию load data", "Открой файл main_test и поправь функцию load_data()."),
            ("我明天上午给你打电话", "我明天上午给你打电话。"),
        ] { #expect(!IntegrityReport.check(raw: raw, edited: edited, level: .correct).reject, "\(edited)") }
    }

    @Test func lightLevelKeepsTheSpokenWords() async {
        func edit(_ raw: String, _ answer: String) async -> String {
            let transport = MockTransport(json: responsesReply(answer))
            return await TextPipeline.edit(raw: raw, mode: light(), provider: { TextProvider(settings: .openAITest, credential: "k", transport: transport) }).output
        }
        #expect(await edit("yesterday I go to the shop and buy a microphone", "Yesterday, I went to the shop and bought a microphone.") == "Yesterday, I go to the shop and buy a microphone.")
        #expect(await edit("ну короче давай завтра", "Давай завтра.") == "Давай завтра.")
        // Not alignable: the transcript stays.
        #expect(await edit("my mom are nice", "My mother is a very nice person.") == "my mom are nice")
    }
}

@Suite struct KeptSpelling {
    private func kept(_ raw: String, _ edited: String, _ level: CleanupLevel = .correct) -> String {
        TextPipeline.keepingSpokenWords(edited, raw: raw, level: level)
    }

    @Test func droppedYoComesBack() {
        #expect(kept("Давай перенесём созвон, пока ещё есть время.", "Давай перенесем созвон, пока еще есть время.") == "Давай перенесём созвон, пока ещё есть время.")
        #expect(kept("ёлка стоит", "Елка стоит.") == "Ёлка стоит.")
    }

    @Test func englishWordsOfMixedSpeechStayEnglish() {
        #expect(kept("Meeting перенесли на завтра, проверь calendar.", "Meeting перенесли на завтра, проверь календарь.") == "Meeting перенесли на завтра, проверь calendar.")
        #expect(kept("Закинь это в backlog и priority поставь.", "Закинь это в бэклог и приоритет поставь.") == "Закинь это в backlog и priority поставь.")
        // Rewriting may choose other words.
        #expect(kept("проверь calendar", "Проверь календарь.", .rewrite) == "Проверь календарь.")
    }

    @Test func realCorrectionsStay() {
        #expect(kept("Сколько время займёт доставка?", "Сколько времени займёт доставка?") == "Сколько времени займёт доставка?")
        #expect(kept("He don't know where is the station.", "He doesn't know where the station is.") == "He doesn't know where the station is.")
        #expect(kept("я купил два apple и он ушёл", "Я купил два apple, и он ушел.") == "Я купил два apple, и он ушёл.")
        #expect(kept("", "Текст.") == "Текст.")
    }
}
