import Foundation
import Testing
@testable import SaidrightCore

/// Real phrasings, with the recogniser's own spelling and missing punctuation.
@Suite struct SpokenLayoutTests {
    private func markdown(_ text: String) -> String? { SpokenLayout.parse(text).map { SmartStructure.render(title: "", blocks: $0) } }
    private func table(_ rows: [String]...) -> String {
        let lines = rows.map { "| " + $0.joined(separator: " | ") + " |" }
        return ([lines[0], "|" + rows[0].map { _ in " --- |" }.joined()] + lines.dropFirst()).joined(separator: "\n")
    }

    @Test func tablesAskedForByVoice() {
        let ai = ["", "ChatGPT", "Gemini", "Copilot"]
        let cases: [(String, String)] = [
            ("Создай таблицу со столбцами ChatGPT, Gemini, Copilot, где будут такие строчки как цена, качество, производительность.", table(ai, ["Цена", "", "", ""], ["Качество", "", "", ""], ["Производительность", "", "", ""])),
            ("Создай таблицу Сахар и соль", table(["Сахар", "Соль"])),
            ("Создай таблицу сравнения со столбцами JGPD, Gemini, Compile", table(["JGPD", "Gemini", "Compile"])),
            ("Составь таблицу со столбцами Grok, Gemini и Copilot где будет проводиться сравнение По критериям цена, производительность, качество", table(["", "Grok", "Gemini", "Copilot"], ["Цена", "", "", ""], ["Производительность", "", "", ""], ["Качество", "", "", ""])),
            ("Нужна таблица с тремя столбцами, Чаржи Петей, Клод и Джеминой, Скорость высокая, средняя, низкая Контекст 400 тысяч, 1 миллион, 2 миллиона", table(["", "Чаржи Петей", "Клод", "Джеминой"], ["Скорость", "высокая", "средняя", "низкая"], ["Контекст", "400 тысяч", "1 миллион", "2 миллиона"])),
            ("Создать таблицу, где В строках будут Чаджи Пити, Клод, Джейминай и Копайлот А в строках будут критерии Цена, Качество, Производительность", table(["", "Чаджи Пити", "Клод", "Джейминай", "Копайлот"], ["Цена", "", "", "", ""], ["Качество", "", "", "", ""], ["Производительность", "", "", "", ""])),
            ("Make a table of Moscow, Paris and London and their population 1 million, 2 million and 3 million peoples", table(["", "Moscow", "Paris", "London"], ["Population", "1 million", "2 million", "3 million"])),
            ("Make a table of New York and Moscow with population 1 million and 2 billion people", table(["", "New York", "Moscow"], ["Population", "1 million", "2 billion"])),
            ("Please make a table with New York and Moscow", table(["New York", "Moscow"])),
            ("короче смотри у нас будет таблица где будет два столбца один это чад gpt второй столбец это клоот", table(["Чад gpt", "Клоот"])),
            ("Состоит таблицё сравнения Gemini, Cloud и Chargpt", table(["Gemini", "Cloud", "Chargpt"])),
            ("Сставь таблицу со столбцами Grog, Gemini и Copilot", table(["Grog", "Gemini", "Copilot"])),
            ("Сделай таблицу: имя, возраст, город. Анна, 25, Москва. Пётр, 30, Казань.", table(["Имя", "Возраст", "Город"], ["Анна", "25", "Москва"], ["Пётр", "30", "Казань"])),
            ("Make a table with columns name, price and stock. Apples, 2 dollars, 40. Pears, 3 dollars, 12.", table(["Name", "Price", "Stock"], ["Apples", "2 dollars", "40"], ["Pears", "3 dollars", "12"])),
            ("Mach eine Tabelle mit den Spalten Name, Preis und Menge. Brot, 3 Euro, 2. Käse, 5 Euro, 1.", table(["Name", "Preis", "Menge"], ["Brot", "3 Euro", "2"], ["Käse", "5 Euro", "1"])),
            ("Haz una tabla con las columnas nombre, precio y cantidad. Pan, 2 euros, 3. Queso, 5 euros, 1.", table(["Nombre", "Precio", "Cantidad"], ["Pan", "2 euros", "3"], ["Queso", "5 euros", "1"])),
            ("Таблица. Столбцы: понедельник, вторник, среда. Строки: утро, день, вечер.", table(["", "Понедельник", "Вторник", "Среда"], ["Утро", "", "", ""], ["День", "", "", ""], ["Вечер", "", "", ""])),
            ("Привет! Скинь, пожалуйста, данные. Нужна таблица с колонками имя, дата и статус. Первая строка: Марина, 5 января, готово. Вторая строка: Олег, 7 января, в работе. Спасибо!", "Привет! Скинь, пожалуйста, данные.\n\n" + table(["Имя", "Дата", "Статус"], ["Марина", "5 января", "готово"], ["Олег", "7 января", "в работе"]) + "\n\nСпасибо!"),
            ("Привет, нужна таблица с тремя столбцами: ChatGPT, Claude и Gemini. Сравнение по критериям. Скорость: у ChatGPT высокая, у Claude средняя, у Gemini высокая. Цена: 20, 20 и 20 долларов. Спасибо!", "Привет!\n\n" + table(["", "ChatGPT", "Claude", "Gemini"], ["Скорость", "высокая", "средняя", "высокая"], ["Цена", "20 долларов", "20 долларов", "20 долларов"]) + "\n\nСпасибо!"),
            ("Мне нужна таблица с тремя столбцами: ChatGPT, Claude и Gemini. В первой строке цена: 20 долларов, 20 долларов и 20 долларов. Во второй строке контекст: 128 тысяч, 200 тысяч и миллион.", table(["", "ChatGPT", "Claude", "Gemini"], ["Цена", "20 долларов", "20 долларов", "20 долларов"], ["Контекст", "128 тысяч", "200 тысяч", "миллион"])),
        ]
        for (spoken, expected) in cases { #expect(markdown(spoken) == expected, "\(spoken)") }
    }

    @Test func listsAskedForByVoice() {
        let cases: [(String, String)] = [
            ("Сделай список покупок: молоко, хлеб, яйца и сыр.", "Список покупок:\n\n- Молоко\n- Хлеб\n- Яйца\n- Сыр"),
            ("Сделай список покупок молоко, хлеб, яйца", "Список покупок:\n\n- Молоко\n- Хлеб\n- Яйца"),
            ("Список задач: позвонить врачу, оплатить интернет, забрать посылку.", "Список задач:\n\n- [ ] Позвонить врачу\n- [ ] Оплатить интернет\n- [ ] Забрать посылку"),
            ("Сделай чек-лист. Паспорт, билеты, зарядка, наушники.", "- [ ] Паспорт\n- [ ] Билеты\n- [ ] Зарядка\n- [ ] Наушники"),
            ("Напиши нумерованный список: открыть проект, запустить тесты, отправить отчёт.", "1. Открыть проект\n2. Запустить тесты\n3. Отправить отчёт"),
            ("Make a bullet list: milk, bread, eggs and butter.", "- Milk\n- Bread\n- Eggs\n- Butter"),
            ("Give me a checklist with book the flight, renew the passport and call the hotel.", "- [ ] Book the flight\n- [ ] Renew the passport\n- [ ] Call the hotel"),
            ("Make a shopping list: milk, bread, and butter.", "Shopping list:\n\n- Milk\n- Bread\n- Butter"),
            ("Numbered list. Open the app. Press the key. Start talking. Thanks!", "1. Open the app\n2. Press the key\n3. Start talking\n\nThanks!"),
            ("Пункт первый: собрать требования. Пункт второй: сделать макет. Пункт третий: показать клиенту.", "1. Собрать требования\n2. Сделать макет\n3. Показать клиенту"),
            ("Первое: проверить почту. Второе: ответить Марине. Третье: закрыть счёт.", "1. Проверить почту\n2. Ответить Марине\n3. Закрыть счёт"),
            ("Ребята, привет. План на сегодня списком: созвон в десять, правки по макету, отправка клиенту. Если что, пишите.", "Ребята, привет.\n\nПлан на сегодня:\n\n- Созвон в десять\n- Правки по макету\n- Отправка клиенту\n\nЕсли что, пишите."),
            ("Erstelle eine Liste: Milch, Brot, Eier und Käse.", "- Milch\n- Brot\n- Eier\n- Käse"),
            ("Haz una lista: leche, pan, huevos y queso.", "- Leche\n- Pan\n- Huevos\n- Queso"),
            ("Bullet point fix the login page bullet point update the docs bullet point ship on Friday", "- Fix the login page\n- Update the docs\n- Ship on Friday"),
            ("Список: молоко, следующий пункт хлеб, следующий пункт яйца", "- Молоко\n- Хлеб\n- Яйца"),
            ("Давай списком. Во-первых, цена слишком высокая. Во-вторых, сроки не подходят. В-третьих, нет гарантии.", "1. Цена слишком высокая\n2. Сроки не подходят\n3. Нет гарантии"),
            ("First, check the logs. Second, restart the server. Finally, tell the team.", "1. Check the logs\n2. Restart the server\n3. Tell the team"),
            ("Мне нужно сделать три вещи: написать отчёт, проверить почту, позвонить в банк. До пятницы.", "Мне нужно сделать три вещи:\n\n- [ ] Написать отчёт\n- [ ] Проверить почту\n- [ ] Позвонить в банк\n\nДо пятницы."),
            ("列一个清单：牛奶、面包、鸡蛋。", "- 牛奶\n- 面包\n- 鸡蛋"),
        ]
        for (spoken, expected) in cases { #expect(markdown(spoken) == expected, "\(spoken)") }
    }

    @Test func moreWaysToAsk() {
        let cases: [(String, String)] = [
            ("Сделай, пожалуйста, таблицу: товар, цена, количество. Молоко, 90 рублей, 2. Хлеб, 50 рублей, 1.", table(["Товар", "Цена", "Количество"], ["Молоко", "90 рублей", "2"], ["Хлеб", "50 рублей", "1"])),
            ("Мне нужна таблица, в которой будет три колонки: дата, задача, ответственный.", table(["Дата", "Задача", "Ответственный"])),
            ("Нужна таблица. Колонки имя и телефон. Анна 555 12 34, Борис 555 77 88.", table(["Имя", "Телефон"], ["Анна", "555 12 34"], ["Борис", "555 77 88"])),
            ("Создай таблицу из двух столбцов: плюсы и минусы. Плюсы: быстро, дёшево. Минусы: шумно, далеко.", table(["Плюсы", "Минусы"], ["Быстро", "шумно"], ["Дёшево", "далеко"])),
            ("Сравни в таблице Figma и Sketch по критериям цена, скорость, плагины.", table(["", "Figma", "Sketch"], ["Цена", "", ""], ["Скорость", "", ""], ["Плагины", "", ""])),
            ("Можешь сделать таблицу с колонками день, упражнение, подходы? Понедельник, присед, 5. Среда, жим, 4.", table(["День", "Упражнение", "Подходы"], ["Понедельник", "присед", "5"], ["Среда", "жим", "4"])),
            ("I need a table with three columns: name, role, email. Anna, designer, anna@site.com. Ben, developer, ben@site.com.", table(["Name", "Role", "Email"], ["Anna", "designer", "anna@site.com"], ["Ben", "developer", "ben@site.com"])),
            ("Create a table comparing Notion, Obsidian and Bear by price, speed and sync.", table(["", "Notion", "Obsidian", "Bear"], ["Price", "", "", ""], ["Speed", "", "", ""], ["Sync", "", "", ""])),
            ("Fais un tableau avec les colonnes nom, prix et stock. Pommes, 2 euros, 40.", table(["Nom", "Prix", "Stock"], ["Pommes", "2 euros", "40"])),
            ("Нужна таблица расходов: аренда 40 тысяч, еда 15 тысяч, такси 5 тысяч.", table(["Аренда", "Еда", "Такси"], ["40 тысяч", "15 тысяч", "5 тысяч"])),
            ("Привет, Анна, сделай список задач: позвонить врачу, оплатить интернет, забрать посылку.", "Привет, Анна!\n\nСписок задач:\n\n- [ ] Позвонить врачу\n- [ ] Оплатить интернет\n- [ ] Забрать посылку"),
            ("Запиши список дел на завтра: сходить в банк, забрать костюм, купить подарок маме.", "Список дел на завтра:\n\n- [ ] Сходить в банк\n- [ ] Забрать костюм\n- [ ] Купить подарок маме"),
            ("Составь список вопросов к интервью. Как вы пришли в профессию? Что самое сложное? Какие планы?", "Список вопросов к интервью:\n\n- Как вы пришли в профессию?\n- Что самое сложное?\n- Какие планы?"),
            ("Дай мне список из трёх пунктов: скорость, точность, цена.", "- Скорость\n- Точность\n- Цена"),
            ("Смотри, пункт один, цена. Пункт два, сроки. Пункт три, гарантия.", "1. Цена\n2. Сроки\n3. Гарантия"),
            ("Привет, Оля! Список документов: паспорт, справка, две фотографии. Привези, пожалуйста, в среду.", "Привет, Оля!\n\nСписок документов:\n\n- Паспорт\n- Справка\n- Две фотографии\n\nПривези, пожалуйста, в среду."),
        ]
        for (spoken, expected) in cases { #expect(markdown(spoken) == expected, "\(spoken)") }
        for text in ["Сделай таблицу и отправь мне завтра.", "Can you make a table for the report and send it to me, please?", "Нужен список сотрудников, контакты и адреса офисов, пришлите до пятницы.", "Напиши пост про таблицы в экселе, коротко и смешно.", "Напиши письмо клиенту: проект готов, счёт приложен, ждём оплату.", "I have three questions: when do we start, who is paying, and what is the deadline?"] {
            #expect(SpokenLayout.parse(text) == nil, "\(text)")
        }
    }

    @Test func paragraphsAndHeadings() {
        #expect(markdown("Встреча прошла хорошо. Новый абзац. Завтра пришлю смету.") == "Встреча прошла хорошо.\n\nЗавтра пришлю смету.")
        #expect(markdown("Best regards, new line, Anna") == "Best regards.\nAnna")
        #expect(markdown("Заголовок: план на неделю. Сделай список: макет, вёрстка, тесты.") == "## План на неделю\n\n- Макет\n- Вёрстка\n- Тесты")
    }

    @Test func ordinarySpeechStaysAsItIs() {
        for text in [
            "Я положил документы на таблицу с размерами, посмотри, когда сможешь.",
            "Список гостей уже у Марины, я ей вчера отправил.",
            "The table in the kitchen is broken, can you fix it?",
            "Посмотри таблицу, которую я скинул вчера, там ошибка в третьей колонке.",
            "Мне нужна таблица, которую ты вчера скинул, там цена, сроки и контакты.",
            "I saw your list and I think we should talk tomorrow.",
            "I need the list from yesterday, the budget and the slides.",
            "У нас есть список, но он старый.",
            "Der Tisch ist frei, die Tabelle von gestern stimmt nicht mehr.",
            "На первое суп, на второе котлеты, на третье компот.",
            "Во-первых, спасибо. Во-вторых, я согласен.",
            "Напиши это с новой строки и отправь.",
            "Он сказал: приходи завтра, если сможешь, я буду дома.",
            "Заголовок мне не нравится, поменяй его, пожалуйста.",
            "Сделай список гостей и отправь Марине.",
            "First I went home, then I slept.",
            "Book a table for two, please, near the window and not too late.",
            "I'll put it on the table, next to the keys and the phone.",
        ] { #expect(SpokenLayout.parse(text) == nil, "\(text) → \(markdown(text) ?? "")") }
    }

    /// Better no table than half of one: the language model gets these.
    @Test func unclearTablesAreNotGuessed() {
        #expect(SpokenLayout.parse("Can you put this in a table? The columns are plan, price and storage. Basic costs 5 euros and has 10 gigabytes, Pro costs 12 euros and has 100 gigabytes.") == nil)
        #expect(SpokenLayout.parse("привет нужна таблица с тремя столбцами ChatGPT Claude и Gemini скорость у ChatGPT высокая у Claude средняя у Gemini высокая") == nil)
        #expect(!SpokenLayout.asksForTable("Если я скажу фразу «Создай таблицу», он её не создаёт."))
        #expect(SpokenLayout.asksForTable("Создай таблицу «Расходы» за март."))
        #expect(SpokenLayout.asksForTable("Can you put this in a table? The columns are plan and price."))
        #expect(!SpokenLayout.asksForTable("The table in the kitchen is broken."))
    }
}
