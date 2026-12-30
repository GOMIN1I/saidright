import Foundation

/// A dictation that is nothing but a list of things to do ("купить молоко, написать Арсену,
/// закончить монтаж", "I need to buy milk, call Anna and finish the edit"). A small model called
/// the same sentence a list in one attempt and prose in the next, so this case follows rules.
/// Everything that is not clearly such a list is left to the model.
enum TaskList {
    static func parse(_ text: String) -> [SmartStructure.Block]? {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = body.last, ".!".contains(last) { body.removeLast() }
        // One sentence, without a question, a remark after a dash or a second thought.
        guard body.count < 600, body.rangeOfCharacter(from: CharacterSet(charactersIn: ".?!…—–:;\n\"«»()")) == nil else { return nil }
        var parts = body.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, !parts.contains("") else { return nil }
        if let steps = steps(parts) { return [SmartStructure.Block(kind: .numbered, items: steps)] }

        var intro = ""
        if let range = parts[0].range(of: introduction, options: [.regularExpression, .caseInsensitive]) {
            intro = parts[0][range].trimmingCharacters(in: .whitespaces)
            parts[0] = String(parts[0][range.upperBound...]).trimmingCharacters(in: .whitespaces)
            // "Мне …" or "Wir …" alone introduces a sentence, not tasks.
            guard intro.lowercased().range(of: "(?:надо|нужно|необходимо|бы|сегодня|завтра|today|tomorrow|to|must|should|muss|müssen)$", options: .regularExpression) != nil else { return nil }
        }
        // "…, закончить монтаж и отправить работу": two tasks only if both halves are one.
        for conjunction in [" и ", " and ", " und "] {
            guard let last = parts.last, let range = last.range(of: conjunction, options: .backwards) else { continue }
            let halves = [String(last[..<range.lowerBound]), String(last[range.upperBound...])]
            if halves.allSatisfy({ isTask($0, introduced: !intro.isEmpty) }) { parts.removeLast(); parts += halves }
        }
        for prefix in ["и ", "and ", "und ", "а также ", "and then "] where parts.last!.lowercased().hasPrefix(prefix) {
            parts[parts.count - 1] = String(parts.last!.dropFirst(prefix.count))
        }
        guard parts.count >= 3, parts.allSatisfy({ isTask($0, introduced: !intro.isEmpty) }),
              // "Жить, любить и верить": a thought, not errands.
              parts.filter({ $0.contains(" ") }).count * 2 > parts.count else { return nil }
        let list = SmartStructure.Block(kind: .checklist, items: parts.map { $0.prefix(1).uppercased() + $0.dropFirst() })
        guard !intro.isEmpty else { return [list] }
        return [SmartStructure.Block(kind: .paragraph, text: intro.prefix(1).uppercased() + intro.dropFirst() + ":"), list]
    }

    /// "Сначала включи камеру, потом проверь звук и затем начни запись": three or more steps, each
    /// with its word of order and a verb that tells someone what to do.
    private static func steps(_ parts: [String]) -> [String]? {
        let joined = parts.joined(separator: ", ")
        let order = "(?:(?:^|,\\s*|\\s)(?:и |and |und )?|^)(?:(?:сначала|сперва|потом|затем|после этого|далее|дальше|в конце|наконец|first|then|next|after that|finally|lastly)(?=[\\s,]),?\\s*)+"
        guard let regex = try? NSRegularExpression(pattern: order, options: .caseInsensitive) else { return nil }
        let whole = NSRange(joined.startIndex..., in: joined)
        let marks = regex.matches(in: joined, range: whole).compactMap { Range($0.range, in: joined) }
        // The first mark opens the sentence, so nothing is said before the steps.
        guard marks.count >= 3, marks[0].lowerBound == joined.startIndex else { return nil }
        let steps = marks.indices.map { i in
            joined[marks[i].upperBound..<(i + 1 < marks.count ? marks[i + 1].lowerBound : joined.endIndex)].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        }
        let verbs = steps.allSatisfy { step in
            let words = step.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            guard var first = words.first, words.count <= 14 else { return false }
            if first == "не", words.count > 1 { first = words[1] }
            return isRussianInfinitive(first) || isRussianImperative(first) || englishTasks.contains(first) || englishSteps.contains(first)
        }
        return verbs ? steps.map { $0.prefix(1).uppercased() + $0.dropFirst() } : nil
    }

    /// "включи", "нажми", "открой", "проверьте", "поставь"; not the past "пошли", "купили".
    private static func isRussianImperative(_ word: String) -> Bool {
        word.count >= 4 && !notVerbs.contains(word)
            && word.range(of: "(?:[бвгджзкмнпрстчшщ]и|[аеоуюя]й|[бвдзмнпрст]ь|(?:и|й|ь)те|[ий]с[ья]|итесь|йтесь)$", options: .regularExpression) != nil
            && word.range(of: "(?:ость|ости|ый|ой|ей|ий|ки|ги|ди|ти)$", options: .regularExpression) == nil
            || ["открой", "закрой", "настрой", "войди", "выйди", "зайди", "перейди", "подожди", "найди", "отпусти", "пусти", "запусти", "беги", "помоги", "помой", "вставь"].contains(word)
    }

    private static let englishSteps: Set<String> = ["open", "close", "start", "stop", "turn", "press", "click", "tap", "select", "choose", "go", "put", "cut", "mix", "save", "run", "wait", "connect", "enter", "type", "drag", "move", "switch", "restart", "copy", "paste", "speak", "say", "test"]

    /// Words in front of the first task.
    private static let introduction = "^(?:(?:(?:ну|так|итак|сегодня|завтра|на сегодня|на завтра|мне|нам|ещё|еще|надо|нужно|необходимо|не забыть бы|today|tomorrow|so|okay|i|we|need to|have to|must|should|ich|wir|muss|müssen|heute|morgen|noch)\\s+)+)"

    private static func isTask(_ part: String, introduced: Bool) -> Bool {
        let words = part.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard var first = words.first, words.count <= 9 else { return false }
        if first == "не", words.count > 1 { first = words[1] }
        // The last word of a clause that judges the tasks: "высыпаться полезно", "is important".
        if words.contains(where: { judgements.contains($0) }) { return false }
        if isRussianInfinitive(first) || englishTasks.contains(first) { return true }
        // German puts the verb last: "Ich muss Milch kaufen, Anna anrufen …".
        return introduced && words.count >= 2 && words.last!.range(of: "^\\p{Ll}+(?:en|ern|eln)$", options: .regularExpression) != nil && germanTask(part)
    }

    private static func germanTask(_ part: String) -> Bool {
        // The verb stands in small letters and no other person appears.
        guard let last = part.split(separator: " ").last, last.first?.isLowercase == true else { return false }
        return !part.lowercased().split(separator: " ").contains { ["wir", "sie", "ihr", "er", "es", "ich", "du", "that", "to", "и"].contains($0) }
    }

    private static func isRussianInfinitive(_ word: String) -> Bool {
        guard word.count >= 4, word.range(of: "(?:[аеиоуыюяё]ть|[аеиоуыюяё]ться|[сз]ть|[сз]ти|йти|йтись|чь|чься|сться)$", options: .regularExpression) != nil else { return false }
        return word.range(of: "(?:ость|ости|есть)$", options: .regularExpression) == nil && !notVerbs.contains(word)
    }

    private static let notVerbs: Set<String> = [
        "опять", "пять", "девять", "десять", "мать", "печать", "кровать", "тетрадь", "площадь", "память", "часть", "части", "сеть", "сети", "дети", "нефть", "треть", "путь", "пути", "зять",
        "ночь", "дочь", "речь", "печь", "прочь", "помочь бы", "вести", "почти", "власть", "власти", "страсть", "страсти", "сласти", "масть", "области", "область", "гость", "гости", "кость", "кости", "жесть", "шерсть", "честь", "опасть", "чуть", "пусть", "хоть", "суть", "ртуть", "стать", "быть", "нить", "нити", "плоть", "медь", "прыть", "знать", "смерть",
    ]
    private static let judgements: Set<String> = [
        "полезно", "важно", "вредно", "сложно", "трудно", "легко", "нельзя", "можно", "это", "is", "are", "was", "were", "important", "ist", "sind", "wichtig",
    ]
    /// First words of errands. Verbs that often are nouns or open a remark stay out.
    private static let englishTasks: Set<String> = [
        "add", "answer", "ask", "book", "bring", "buy", "call", "cancel", "charge", "check", "clean", "collect", "confirm", "contact", "cook", "create", "deliver", "download", "edit", "email", "export", "fill", "find", "finish", "fix", "get", "install", "invite", "make", "message", "order", "organise", "organize", "pack", "pay", "pick", "plan", "post", "prepare", "print", "publish", "read", "record", "register", "remove", "renew", "reply", "reserve", "return", "review", "schedule", "send", "sign", "submit", "take", "text", "update", "upload", "wash", "water", "write",
    ]
}
