import Testing
@testable import SaidrightCore

struct TaskListTests {
    private func shown(_ s: String) -> String? { TaskList.parse(s).map { SmartStructure.render(title: "", blocks: $0) } }

    @Test func errandsBecomeAChecklist() {
        #expect(shown("Купить молоко, написать Арсену, закончить монтаж и отправить преподавателю работу.") == "- [ ] Купить молоко\n- [ ] Написать Арсену\n- [ ] Закончить монтаж\n- [ ] Отправить преподавателю работу")
        #expect(shown("Завтра мне нужно забрать посылку, оплатить интернет и не забыть полить цветы") == "Завтра мне нужно:\n\n- [ ] Забрать посылку\n- [ ] Оплатить интернет\n- [ ] Не забыть полить цветы")
        #expect(shown("Купить хлеб и сыр, помочь маме, найти ключи.") == "- [ ] Купить хлеб и сыр\n- [ ] Помочь маме\n- [ ] Найти ключи")
        #expect(shown("I need to buy milk, call Anna and finish the edit.") == "I need to:\n\n- [ ] Buy milk\n- [ ] Call Anna\n- [ ] Finish the edit")
        #expect(shown("Buy milk, call Anna, and send the report") == "- [ ] Buy milk\n- [ ] Call Anna\n- [ ] Send the report")
        #expect(shown("Ich muss Milch kaufen, Anna anrufen und den Bericht schicken.") == "Ich muss:\n\n- [ ] Milch kaufen\n- [ ] Anna anrufen\n- [ ] Den Bericht schicken")
    }

    @Test func stepsBecomeANumberedList() {
        let camera = "1. Включи камеру\n2. Проверь звук\n3. Начни запись"
        #expect(shown("Сначала включи камеру, потом проверь звук, и затем начни запись.") == camera)
        #expect(shown("Сначала включи камеру, потом проверь звук и затем начни запись") == camera)
        #expect(shown("Сперва открой настройки, затем нажми на перевод, потом выбери язык, и наконец скачай модель.") == "1. Открой настройки\n2. Нажми на перевод\n3. Выбери язык\n4. Скачай модель")
        #expect(shown("First open the settings, then choose a language, and finally press save.") == "1. Open the settings\n2. Choose a language\n3. Press save")
        #expect(shown("Сначала я пошёл домой, потом поужинал, и затем лёг спать.") == nil)
        #expect(shown("Сначала пошли домой, потом купили хлеб, затем сели за стол.") == nil)
        #expect(shown("First we met Anna, then we had lunch, and then we went home.") == nil)
        #expect(shown("Сначала новости, потом погода, затем фильм.") == nil)
    }

    @Test(arguments: ["Book a table for Friday.", "I need to call the bank, finish the report, and book a table for Friday.", "Can you reserve a table for two at seven?", "Put the keys on the table.", "We need a new kitchen table and four chairs.", "Is there a free table by the window?", "Il faut réserver une table pour ce soir."])
    func aTableToSitAtIsNoLayout(_ text: String) {
        #expect(!SpokenLayout.asksForTable(text))
        #expect(!SmartStructure.requestsTable(text))
        #expect(SpokenLayout.parse(text) == nil)
    }

    @Test(arguments: ["Make a table with columns name and price.", "Create a table for Monday with columns task and time.", "Put it in a table: Oslo 700, Rome 3000.", "I need a table comparing iPhone and Pixel."])
    func aTableWithDataStillIs(_ text: String) {
        #expect(SpokenLayout.asksForTable(text) && SmartStructure.requestsTable(text))
    }

    @Test(arguments: [
        "Ходить в спортзал, правильно питаться и высыпаться полезно.",
        "Жить, любить и верить.",
        "Купить молоко и написать Арсену.",
        "Привет, я хочу купить молоко, написать Арсену и закончить монтаж.",
        "Купи молоко, напиши Арсену и закончи монтаж.",
        "Быть рядом, слушать музыку, смотреть на море — вот и всё.",
        "Можешь купить молоко, написать Арсену и закончить монтаж?",
        "Опять дождь, пять минут, почти приехал.",
        "Новость хорошая, часть денег пришла, гости довольны.",
        "Call me maybe, he said, and left the room.",
        "Read the book, it is great, and call me.",
        "Wir gehen essen, die Kinder spielen draußen und die Katzen schlafen.",
        "Купить молоко, а то он расстроится, написать Арсену.",
    ]) func ordinarySentencesStay(_ text: String) {
        #expect(shown(text) == nil)
    }
}
