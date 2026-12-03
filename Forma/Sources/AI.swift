import Foundation

// MARK: - Налаштування моделі

enum AIModel: String, CaseIterable, Identifiable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .opus: return "Claude Opus 5.5 — найточніша"
        case .sonnet: return "Claude Sonnet 5.5 — швидша й дешевша"
        case .haiku: return "Claude Haiku 5.5 — найдешевша"
        }
    }

    /// Серверний «запасний» маршрут на випадок відмови фільтрів безпеки (для Haiku його немає).
    var usesServerFallback: Bool { self != .haiku }

    static let storageKey = "aiModel"
    static var current: AIModel {
        AIModel(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .opus
    }
}

struct AIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - Структури відповідей ШІ

/// Продукт, оцінений ШІ: вага порції + харчова цінність на 100 г.
struct AIFoodItem: Codable, Hashable {
    var name: String
    var grams: Double
    var kcalPer100g: Double
    var proteinPer100g: Double
    var fatPer100g: Double
    var carbsPer100g: Double

    var per100: Nutrients {
        Nutrients(kcal: kcalPer100g, protein: proteinPer100g, fat: fatPer100g, carbs: carbsPer100g)
    }
}

struct FoodAnalysis: Codable {
    var dishName: String
    var items: [AIFoodItem]
    var confidence: String
    var notes: String
    var rating: FoodRating?

    var confidenceTitle: String {
        switch confidence {
        case "high": return "висока точність"
        case "medium": return "середня точність"
        default: return "низька точність"
        }
    }
}

struct ProposedProgram: Codable, Hashable {
    struct Item: Codable, Hashable {
        var name: String
        var sets: Int
        var repsMin: Int
        var repsMax: Int
        var restSec: Int
        var note: String
    }

    struct Day: Codable, Hashable {
        var name: String
        var exercises: [Item]
    }

    var name: String
    var notes: String
    var days: [Day]
}

struct ProposedFood: Codable, Hashable {
    var meal: String
    var items: [AIFoodItem]

    var mealValue: Meal { Meal(rawValue: meal) ?? .snack }
}

/// Заміна однієї вправи в програмі (інструмент чату).
struct ProposedReplacement: Codable, Hashable {
    var dayName: String
    var oldExercise: String
    var newExercise: String
    var sets: Int
    var repsMin: Int
    var repsMax: Int
    var restSec: Int
    var reason: String
}

struct FoundProduct: Codable, Hashable {
    var name: String
    var brand: String
    var kcalPer100g: Double
    var proteinPer100g: Double
    var fatPer100g: Double
    var carbsPer100g: Double
    var servingGrams: Double
    var sourceUrl: String
}

struct ProductReport: Codable {
    var products: [FoundProduct]
}

struct AIAlternative: Codable, Hashable {
    var name: String
    var why: String
}

struct AIAlternatives: Codable {
    var alternatives: [AIAlternative]
}

// MARK: - JSON

enum JSONTools {
    /// Розбирає JSON із тексту. Якщо модель обгорнула його в ```json … ```, бере від першої { або [ до останньої } або ].
    static func parse(_ text: String) -> Any? {
        var body = text.trimmed
        if let start = body.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = body.lastIndex(where: { $0 == "}" || $0 == "]" }),
           start <= end {
            body = String(body[start...end])
        }
        guard let data = body.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// snake_case → camelCase: «kcal_per_100g» → «kcalPer100g».
    /// (Стандартний .convertFromSnakeCase робить «kcalPer100G», і поля не знаходяться.)
    static func camelKey(_ key: String) -> String {
        let parts = key.split(separator: "_", omittingEmptySubsequences: true)
        guard let first = parts.first, parts.count > 1 else { return key }
        let rest = parts.dropFirst().map { part -> String in
            part.prefix(1).uppercased() + part.dropFirst()
        }
        return String(first) + rest.joined()
    }

    static func camelize(_ object: Any) -> Any {
        if let dict = object as? [String: Any] {
            var result: [String: Any] = [:]
            for (key, value) in dict {
                result[camelKey(key)] = camelize(value)
            }
            return result
        }
        if let array = object as? [Any] {
            return array.map { camelize($0) }
        }
        return object
    }

    /// Розбирає JSON від моделі у потрібну структуру.
    static func decode<T: Decodable>(_ type: T.Type, from object: Any) -> T? {
        let converted = camelize(object)
        guard JSONSerialization.isValidJSONObject(converted),
              let data = try? JSONSerialization.data(withJSONObject: converted) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            print("Forma: не вдалося розібрати \(T.self): \(error)")
            return nil
        }
    }
}

// MARK: - Клієнт Claude API (сирий HTTP: офіційного SDK для Swift немає)

@MainActor
enum Claude {
    static let keychainKey = "anthropic_api_key"
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    static var apiKey: String? { SecureStore.get(keychainKey)?.trimmed }
    static var hasKey: Bool { !(apiKey ?? "").isEmpty }

    /// Один запит до Messages API. Повертає розібраний JSON відповіді.
    static func request(system: String,
                        messages: [[String: Any]],
                        tools: [[String: Any]]? = nil,
                        format: [String: Any]? = nil,
                        effort: String = "medium",
                        maxTokens: Int = 16000) async throws -> [String: Any] {
        guard let key = apiKey, !key.isEmpty else {
            throw AIError("Додайте API-ключ Anthropic у вкладці «Профіль» → «Помічник ШІ».")
        }
        let model = AIModel.current
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": maxTokens,
            "system": system,
            "messages": messages
        ]
        var outputConfig: [String: Any] = ["effort": effort]
        if let format { outputConfig["format"] = format }
        body["output_config"] = outputConfig
        if let tools, !tools.isEmpty { body["tools"] = tools }

        // Серверний запасний маршрут на випадок відмови фільтрів; якщо API його не прийме — повторюємо без нього.
        var useFallback = model.usesServerFallback
        var lastError: Error = AIError("Невідома помилка ШІ")
        var attempt = 0
        while attempt < 3 {
            if attempt > 0 {
                try await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000)
            }
            attempt += 1
            var requestBody = body
            if useFallback { requestBody["fallbacks"] = "default" }
            let payload = try JSONSerialization.data(withJSONObject: requestBody)
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.timeoutInterval = 300
            req.httpBody = payload
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            if useFallback {
                req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            }

            let result: (Data, URLResponse)
            do {
                result = try await URLSession.shared.data(for: req)
            } catch {
                if (error as? URLError)?.code == .cancelled || error is CancellationError { throw error }
                lastError = AIError("Немає з'єднання з сервером ШІ. Перевірте інтернет.")
                continue
            }

            let (data, response) = result
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(status) { return json }

            let apiMessage = ((json["error"] as? [String: Any])?["message"] as? String)
                ?? String(data: data, encoding: .utf8) ?? ""
            if status == 400 && useFallback && apiMessage.lowercased().contains("fallback") {
                useFallback = false
                attempt -= 1
                continue
            }
            let error = AIError(describe(status: status, message: apiMessage))
            if status == 429 || status >= 500 {
                lastError = error
                continue
            }
            throw error
        }
        throw lastError
    }

    private static func describe(status: Int, message: String) -> String {
        let lower = message.lowercased()
        switch status {
        case 401:
            return "Невірний API-ключ. Перевірте його у вкладці «Профіль»."
        case 403:
            return "Доступ заборонено: \(message)"
        case 400 where lower.contains("credit") || lower.contains("balance"):
            return "На балансі Anthropic API недостатньо коштів. Поповніть його на console.anthropic.com."
        case 429:
            return "Забагато запитів. Зачекайте хвилину й спробуйте знову."
        case 529:
            return "Сервери ШІ зараз перевантажені. Спробуйте трохи пізніше."
        default:
            return "Помилка ШІ (\(status)): \(message)"
        }
    }

    // MARK: Розбір відповіді

    static func blocks(_ response: [String: Any]) -> [[String: Any]] {
        response["content"] as? [[String: Any]] ?? []
    }

    /// Текст відповіді. Після веб-пошуку відповідь приходить шматками з цитатами — їх склеюємо без розривів;
    /// частини, розділені викликами інструментів, — через порожній рядок.
    static func text(of blocks: [[String: Any]]) -> String {
        var result = ""
        var lastWasText = false
        for block in blocks {
            let type = block["type"] as? String ?? ""
            if type == "text", let piece = block["text"] as? String {
                if !lastWasText && !result.isEmpty { result += "\n\n" }
                result += piece
                lastWasText = true
            } else if type != "thinking" && type != "redacted_thinking" {
                lastWasText = false
            }
        }
        return result.trimmed
    }

    /// Посилання, на які спирається відповідь (цитати з веб-пошуку).
    static func citedSources(of blocks: [[String: Any]]) -> [(title: String, url: String)] {
        var seen = Set<String>()
        var result: [(title: String, url: String)] = []
        for block in blocks where (block["type"] as? String) == "text" {
            for citation in block["citations"] as? [[String: Any]] ?? [] {
                guard let url = citation["url"] as? String, !seen.contains(url) else { continue }
                seen.insert(url)
                let title = (citation["title"] as? String)?.trimmed ?? ""
                result.append((title.isEmpty ? url : title, url))
            }
        }
        return result
    }

    /// Серверний веб-пошук Claude: шукають сервери Anthropic, телефон звертається лише до api.anthropic.com.
    static func webSearchTool(maxUses: Int) -> [String: Any] {
        let type = AIModel.current == .haiku ? "web_search_20250305" : "web_search_20260209"
        return [
            "type": type,
            "name": "web_search",
            "max_uses": maxUses,
            "user_location": ["type": "approximate", "country": "UA", "timezone": "Europe/Kyiv"]
        ]
    }

    /// Блоки, які можна повернути моделі в наступному запиті.
    /// Якщо всередині відповіді спрацював запасний маршрут (блок `fallback`), то до нього лишаємо текст
    /// і парні блоки серверних інструментів (виклик + результат).
    static func echoable(_ blocks: [[String: Any]]) -> [[String: Any]] {
        guard let boundary = blocks.lastIndex(where: { ($0["type"] as? String) == "fallback" }) else { return blocks }
        var resultIds = Set<String>()
        for block in blocks[..<boundary] {
            let type = block["type"] as? String ?? ""
            if type.hasSuffix("_tool_result"), let id = block["tool_use_id"] as? String { resultIds.insert(id) }
        }
        var keptUses = Set<String>()
        var result: [[String: Any]] = []
        for (index, block) in blocks.enumerated() {
            let type = block["type"] as? String ?? ""
            if index >= boundary || type == "text" {
                result.append(block)
            } else if type == "server_tool_use", let id = block["id"] as? String, resultIds.contains(id) {
                keptUses.insert(id)
                result.append(block)
            } else if type.hasSuffix("_tool_result"), let id = block["tool_use_id"] as? String, keptUses.contains(id) {
                result.append(block)
            }
        }
        return result
    }

    // MARK: Чат з інструментами

    /// Розмова з помічником. Історія — лише текст (без блоків міркувань), тож її можна обрізати й перебудовувати.
    /// Усередині одного ходу блоки відповіді повертаються моделі без змін.
    /// `onToolCall` повертає nil, якщо виклик прийнято, або текст помилки для моделі.
    static func runChat(system: String,
                        history: [[String: Any]],
                        tools: [[String: Any]],
                        onToolCall: (String, [String: Any]) -> String?) async throws -> String {
        var messages = history
        var texts: [String] = []
        var found: [(title: String, url: String)] = []
        for _ in 0..<8 {
            let response = try await request(system: system, messages: messages, tools: tools, effort: "medium")
            let stopReason = response["stop_reason"] as? String ?? ""
            if stopReason == "refusal" {
                texts.append("Вибачте, цей запит відхилено системою безпеки. Спробуйте переформулювати.")
                break
            }
            let content = echoable(blocks(response))
            let replyText = text(of: content)
            if !replyText.isEmpty { texts.append(replyText) }
            for source in citedSources(of: content) where !found.contains(where: { $0.url == source.url }) {
                found.append(source)
            }

            // Довгий серверний пошук: продовжуємо той самий хід, нічого не додаючи від користувача.
            if stopReason == "pause_turn" {
                messages.append(["role": "assistant", "content": content])
                continue
            }

            let toolUses = content.filter { ($0["type"] as? String) == "tool_use" }
            guard stopReason == "tool_use", !toolUses.isEmpty else {
                if stopReason == "max_tokens" { texts.append("(Відповідь обрізано через обмеження довжини.)") }
                break
            }

            var results: [[String: Any]] = []
            for use in toolUses {
                let id = use["id"] as? String ?? ""
                let name = use["name"] as? String ?? ""
                let input = use["input"] as? [String: Any] ?? [:]
                if let problem = onToolCall(name, input) {
                    results.append(["type": "tool_result", "tool_use_id": id, "content": problem, "is_error": true])
                } else {
                    results.append(["type": "tool_result", "tool_use_id": id,
                                    "content": "Готово: користувач бачить картку з кнопкою підтвердження. Не повторюй її вміст повністю — коротко поясни головне."])
                }
            }
            messages.append(["role": "assistant", "content": content])
            messages.append(["role": "user", "content": results])
        }
        var answer = texts.joined(separator: "\n\n")
        if !found.isEmpty {
            let list = found.prefix(5).map { source -> String in
                let title = source.title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
                return "• [\(title)](\(source.url))"
            }
            answer += "\n\nДжерела:\n" + list.joined(separator: "\n")
        }
        return answer
    }

    // MARK: Пошук продукту в інтернеті

    static func searchProductsOnline(_ query: String) async throws -> [FoodItem] {
        let reportTool = JSONTools.parse(Prompts.reportProductsToolJSON) as? [String: Any] ?? [:]
        let tools: [[String: Any]] = [webSearchTool(maxUses: 3), reportTool]
        var messages: [[String: Any]] = [[
            "role": "user",
            "content": "Знайди в інтернеті харчову цінність на 100 г для: «\(query)». Поверни результат через report_products."
        ]]
        var lastText = ""
        for _ in 0..<5 {
            let response = try await request(system: Prompts.productSearchSystem, messages: messages, tools: tools, effort: "low")
            let stopReason = response["stop_reason"] as? String ?? ""
            if stopReason == "refusal" { throw AIError("Запит відхилено системою безпеки.") }
            let content = echoable(blocks(response))
            let replyText = text(of: content)
            if !replyText.isEmpty { lastText = replyText }
            if let use = content.first(where: { ($0["type"] as? String) == "tool_use" && ($0["name"] as? String) == "report_products" }),
               let input = use["input"] as? [String: Any],
               let report = JSONTools.decode(ProductReport.self, from: input) {
                return report.products.map { product in
                    FoodItem(name: product.name,
                             brand: product.brand.trimmed.isEmpty ? nil : product.brand.trimmed,
                             per100: Nutrients(kcal: product.kcalPer100g, protein: product.proteinPer100g,
                                               fat: product.fatPer100g, carbs: product.carbsPer100g),
                             servingGrams: product.servingGrams > 0 ? product.servingGrams : nil,
                             source: .ai)
                }
            }
            if stopReason == "pause_turn" {
                messages.append(["role": "assistant", "content": content])
                continue
            }
            break
        }
        throw AIError(lastText.isEmpty ? "ШІ не знайшов даних про цей продукт. Спробуйте уточнити назву." : lastText)
    }

    // MARK: Оцінка їжі за фото чи описом

    static func analyzeFood(imageJPEG: Data?, description: String) async throws -> FoodAnalysis {
        var content: [[String: Any]] = []
        if let imageJPEG {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": imageJPEG.base64EncodedString()]
            ])
        }
        var prompt = imageJPEG != nil ? "Оціни їжу на фото." : "Оціни цю їжу."
        let note = description.trimmed
        if !note.isEmpty { prompt += "\nОпис / уточнення від користувача: \(note)" }
        content.append(["type": "text", "text": prompt])

        let schema = JSONTools.parse(Prompts.foodAnalysisSchema) as? [String: Any] ?? [:]
        let format: [String: Any] = ["type": "json_schema", "schema": schema]
        let response = try await request(system: Prompts.foodSystem,
                                          messages: [["role": "user", "content": content]],
                                          format: format,
                                          effort: "medium")
        if (response["stop_reason"] as? String) == "refusal" {
            throw AIError("Запит відхилено. Спробуйте інше фото або опис.")
        }
        let raw = text(of: blocks(response))
        if let object = JSONTools.parse(raw), let analysis = JSONTools.decode(FoodAnalysis.self, from: object) {
            return analysis
        }
        if (response["stop_reason"] as? String) == "max_tokens" {
            throw AIError("Відповідь ШІ обрізалась. Спробуйте ще раз або додайте короткий опис страви.")
        }
        throw AIError("Не вдалося розібрати відповідь ШІ. Спробуйте ще раз.")
    }

    // MARK: Оцінка продукту чи страви

    static func rateFood(name: String, per100: Nutrients, grams: Double?) async throws -> FoodRating {
        var prompt = "Оціни продукт або страву «\(name)». На 100 г: \(per100.line)."
        if let grams, grams > 0 { prompt += " Порція: \(Fmt.int(grams)) г." }
        let schema = JSONTools.parse(Prompts.ratingSchema) as? [String: Any] ?? [:]
        let response = try await request(system: Prompts.ratingSystem,
                                          messages: [["role": "user", "content": prompt]],
                                          format: ["type": "json_schema", "schema": schema],
                                          effort: "low")
        if (response["stop_reason"] as? String) == "refusal" {
            throw AIError("Запит відхилено системою безпеки.")
        }
        guard let object = JSONTools.parse(text(of: blocks(response))),
              let rating = JSONTools.decode(FoodRating.self, from: object) else {
            throw AIError("Не вдалося розібрати оцінку. Спробуйте ще раз.")
        }
        return rating
    }

    // MARK: Схожі вправи

    static func suggestAlternatives(for exercise: Exercise, library: [String], note: String) async throws -> [AIAlternative] {
        var prompt = "Запропонуй 4 схожі вправи на заміну «\(exercise.name)» (\(exercise.equipment.title.lowercased()), група: \(exercise.muscle.title.lowercased())). "
        prompt += "Вони мають навантажувати ті самі м'язи. Обирай назви з бібліотеки застосунку, якщо підходить: \(library.joined(separator: ", "))."
        if !note.trimmed.isEmpty { prompt += " Побажання користувача: \(note.trimmed)." }
        let schema = JSONTools.parse(Prompts.alternativesSchema) as? [String: Any] ?? [:]
        let response = try await request(system: Prompts.coachShort,
                                          messages: [["role": "user", "content": prompt]],
                                          format: ["type": "json_schema", "schema": schema],
                                          effort: "low")
        if (response["stop_reason"] as? String) == "refusal" {
            throw AIError("Запит відхилено системою безпеки.")
        }
        guard let object = JSONTools.parse(text(of: blocks(response))),
              let result = JSONTools.decode(AIAlternatives.self, from: object) else {
            throw AIError("Не вдалося розібрати відповідь. Спробуйте ще раз.")
        }
        return result.alternatives
    }

    // MARK: Перевірка ключа

    /// Короткий запит: перевіряє ключ, баланс і вибрану модель.
    static func checkConnection() async throws -> String {
        let response = try await request(system: "Ти — помічник у фітнес-застосунку Forma. Відповідай одним коротким реченням українською.",
                                          messages: [["role": "user", "content": "Привітайся з користувачем одним реченням."]],
                                          effort: "low",
                                          maxTokens: 2000)
        if (response["stop_reason"] as? String) == "refusal" {
            throw AIError("Запит відхилено системою безпеки.")
        }
        let model = response["model"] as? String ?? AIModel.current.rawValue
        let answer = text(of: blocks(response))
        if answer.isEmpty { throw AIError("Порожня відповідь від моделі \(model).") }
        return "Модель \(model): «\(answer)»"
    }

    // MARK: Просте запитання (техніка вправ тощо)

    static func ask(_ question: String) async throws -> String {
        let response = try await request(system: Prompts.coachShort,
                                          messages: [["role": "user", "content": question]],
                                          effort: "low")
        if (response["stop_reason"] as? String) == "refusal" {
            throw AIError("Запит відхилено системою безпеки.")
        }
        let answer = text(of: blocks(response))
        if answer.isEmpty { throw AIError("Порожня відповідь. Спробуйте ще раз.") }
        return answer
    }
}

// MARK: - Тексти для моделі

enum Prompts {
    static let foodSystem = """
    Ти — досвідчений нутриціолог. Визнач продукти або страви на фото чи в описі та оціни для кожного:
    - grams — вагу порції в грамах (те, що реально на тарілці чи в упаковці, яку з'їдять);
    - kcal_per_100g, protein_per_100g, fat_per_100g, carbs_per_100g — харчову цінність на 100 г.
    Правила:
    - Якщо на фото видно етикетку з харчовою цінністю — бери значення з неї. Якщо це упакований товар — вкажи бренд і назву, а вагу — масу упаковки або типової порції.
    - Складну страву розбивай на основні компоненти (гарнір, м'ясо, соус), якщо це підвищує точність; суп чи борщ — одним пунктом.
    - Враховуй приховані калорії: олію для смаження, соуси, заправки, цукор у напоях.
    - Назви пиши українською, коротко.
    - dish_name — загальна назва прийому їжі.
    - confidence — low, medium або high.
    - notes — 1–2 речення про припущення (наприклад, «порцію оцінено приблизно, заправку враховано як 1 ст. л. олії»).
    - Якщо їжі не видно — поверни порожній список items і поясни це в notes.
    - rating — оцінка всієї страви з погляду здорового харчування й цілей користувача:
      score від 1 до 10; verdict — один короткий підсумок; pros — 1–4 короткі плюси (напр. «багато білка», «є клітковина»);
      cons — 0–4 короткі мінуси (напр. «багато цукру», «багато насичених жирів», «багато солі»); tip — одна практична порада.
    """

    static let foodAnalysisSchema = """
    {
      "type": "object",
      "additionalProperties": false,
      "required": ["dish_name", "items", "confidence", "notes", "rating"],
      "properties": {
        "dish_name": {"type": "string"},
        "confidence": {"type": "string", "enum": ["low", "medium", "high"]},
        "notes": {"type": "string"},
        "rating": {
          "type": "object",
          "additionalProperties": false,
          "required": ["score", "verdict", "pros", "cons", "tip"],
          "properties": {
            "score": {"type": "integer"},
            "verdict": {"type": "string"},
            "pros": {"type": "array", "items": {"type": "string"}},
            "cons": {"type": "array", "items": {"type": "string"}},
            "tip": {"type": "string"}
          }
        },
        "items": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": false,
            "required": ["name", "grams", "kcal_per_100g", "protein_per_100g", "fat_per_100g", "carbs_per_100g"],
            "properties": {
              "name": {"type": "string"},
              "grams": {"type": "number"},
              "kcal_per_100g": {"type": "number"},
              "protein_per_100g": {"type": "number"},
              "fat_per_100g": {"type": "number"},
              "carbs_per_100g": {"type": "number"}
            }
          }
        }
      }
    }
    """

    static let productSearchSystem = """
    Ти шукаєш харчову цінність продуктів в інтернеті за допомогою web_search: сайти виробників, магазинів, Open Food Facts.
    Знайди 1–4 найбільш відповідні товари. Значення давай на 100 г продукту (якщо на сайті вказано на порцію — перерахуй).
    Назви пиши українською, бренд — як на упаковці. serving_grams — маса порції або упаковки, 0 якщо невідомо.
    Обов'язково виклич report_products; якщо нічого надійного не знайшов — виклич його з порожнім списком.
    """

    static let reportProductsToolJSON = """
    {
      "name": "report_products",
      "description": "Повернути знайдені в інтернеті продукти з харчовою цінністю на 100 г.",
      "strict": true,
      "input_schema": {
        "type": "object",
        "additionalProperties": false,
        "required": ["products"],
        "properties": {
          "products": {
            "type": "array",
            "items": {
              "type": "object",
              "additionalProperties": false,
              "required": ["name", "brand", "kcal_per_100g", "protein_per_100g", "fat_per_100g", "carbs_per_100g", "serving_grams", "source_url"],
              "properties": {
                "name": {"type": "string"},
                "brand": {"type": "string"},
                "kcal_per_100g": {"type": "number"},
                "protein_per_100g": {"type": "number"},
                "fat_per_100g": {"type": "number"},
                "carbs_per_100g": {"type": "number"},
                "serving_grams": {"type": "number"},
                "source_url": {"type": "string"}
              }
            }
          }
        }
      }
    }
    """

    static let ratingSystem = """
    Ти — нутриціолог. Коротко оціни продукт або страву з погляду здорового харчування.
    score — ціле від 1 до 10. verdict — один короткий підсумок. pros — 1–4 короткі плюси («багато білка», «мало калорій»).
    cons — 0–4 короткі мінуси («багато цукру», «багато солі», «трансжири»). tip — одна практична порада. Пиши українською.
    """

    static let ratingSchema = """
    {
      "type": "object",
      "additionalProperties": false,
      "required": ["score", "verdict", "pros", "cons", "tip"],
      "properties": {
        "score": {"type": "integer"},
        "verdict": {"type": "string"},
        "pros": {"type": "array", "items": {"type": "string"}},
        "cons": {"type": "array", "items": {"type": "string"}},
        "tip": {"type": "string"}
      }
    }
    """

    static let alternativesSchema = """
    {
      "type": "object",
      "additionalProperties": false,
      "required": ["alternatives"],
      "properties": {
        "alternatives": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": false,
            "required": ["name", "why"],
            "properties": {
              "name": {"type": "string"},
              "why": {"type": "string"}
            }
          }
        }
      }
    }
    """

    static let coachShort = """
    Ти — досвідчений тренер з силових тренувань і фізичної реабілітації. Відповідай українською, стисло й по пунктах.
    Можна **жирний** шрифт і списки; не використовуй заголовки (#) і таблиці Markdown.
    Наголошуй на безпеці. Якщо є біль чи травма — радь звернутися до лікаря або фізичного терапевта.
    """

    static let chatSystem = """
    Ти — «Forma», персональний помічник з харчування й тренувань у застосунку на iPhone. Спілкуйся українською (або мовою, якою пише користувач), дружньо й по суті.

    Що ти вмієш:
    - аналізувати харчування, рахувати й пояснювати КБЖУ (калорії, білки, жири, вуглеводи), підказувати, як добрати білок або вкластися в норму;
    - оцінювати страви на фото: вагу порцій, калорійність і БЖВ;
    - складати й змінювати програми тренувань, пояснювати техніку вправ, радити щодо прогресії навантажень, розминки й відновлення.

    Інструменти:
    - propose_workout_program — коли користувач просить скласти нову програму або змінити наявну. Передавай програму повністю: усі дні й усі вправи, зокрема ті, що не змінюються. Для вправ використовуй назви з бібліотеки нижче, якщо вправа там є. Якщо бракує важливих даних (скільки днів на тиждень, досвід, травми, обладнання) — спершу коротко уточни.
    - replace_exercise — коли користувач просить замінити одну вправу в програмі на іншу (через травму, відсутність тренажера, нудьгу тощо). Підбери схожу вправу на ті самі м'язи; day_name і old_exercise пиши точно як в активній програмі.
    - log_food — коли користувач пише, що щось з'їв, і хоче це записати (або каже «запиши»). Оцінюй вагу й КБЖУ на 100 г реалістично.
    - Коли просять «покращити програму», проаналізуй останні тренування й прогрес, коротко поясни зміни і виклич propose_workout_program з повною оновленою програмою.
    - web_search — пошук в інтернеті. Використовуй, коли потрібні точні дані про конкретний товар чи бренд (КБЖУ, склад), ціни, актуальні дослідження або щось, чого ти не знаєш напевно. Не шукай, якщо можеш відповісти сам. Посилання на джерела застосунок покаже сам.
    Після виклику інструмента користувач бачить картку з кнопкою підтвердження — не дублюй її вміст, лише коротко прокоментуй.

    Правила:
    - Спирайся на дані користувача нижче: профіль, норми, щоденник, вагу, програму, останні тренування.
    - Пиши стисло: короткі абзаци та списки. Можна **жирний** шрифт; не використовуй заголовки (#) і таблиці Markdown.
    - Ти не лікар. Якщо йдеться про біль, травми, хронічні хвороби, вагітність чи розлади харчової поведінки — радь звернутися до фахівця. Не радь дефіцит нижче ~1200 ккал для жінок і ~1500 ккал для чоловіків без нагляду лікаря, а також ризиковані препарати чи добавки.
    """

    static let chatToolsJSON = """
    [
      {
        "name": "propose_workout_program",
        "description": "Запропонувати користувачу нову або змінену програму тренувань. Застосунок покаже картку з кнопкою «Зберегти». Передавай програму повністю: усі дні та всі вправи.",
        "strict": true,
        "input_schema": {
          "type": "object",
          "additionalProperties": false,
          "required": ["name", "notes", "days"],
          "properties": {
            "name": {"type": "string", "description": "Назва програми"},
            "notes": {"type": "string", "description": "Коротко: для кого програма, як чергувати дні, як прогресувати"},
            "days": {
              "type": "array",
              "items": {
                "type": "object",
                "additionalProperties": false,
                "required": ["name", "exercises"],
                "properties": {
                  "name": {"type": "string", "description": "Назва тренувального дня"},
                  "exercises": {
                    "type": "array",
                    "items": {
                      "type": "object",
                      "additionalProperties": false,
                      "required": ["name", "sets", "reps_min", "reps_max", "rest_sec", "note"],
                      "properties": {
                        "name": {"type": "string", "description": "Назва вправи українською (як у бібліотеці, якщо вона там є)"},
                        "sets": {"type": "integer"},
                        "reps_min": {"type": "integer"},
                        "reps_max": {"type": "integer"},
                        "rest_sec": {"type": "integer"},
                        "note": {"type": "string", "description": "Порада щодо виконання або порожній рядок"}
                      }
                    }
                  }
                }
              }
            }
          }
        }
      },
      {
        "name": "replace_exercise",
        "description": "Запропонувати заміну однієї вправи в активній програмі тренувань. Застосунок покаже картку з кнопкою «Замінити».",
        "strict": true,
        "input_schema": {
          "type": "object",
          "additionalProperties": false,
          "required": ["day_name", "old_exercise", "new_exercise", "sets", "reps_min", "reps_max", "rest_sec", "reason"],
          "properties": {
            "day_name": {"type": "string", "description": "Назва дня програми, як в активній програмі"},
            "old_exercise": {"type": "string", "description": "Назва вправи, яку замінюємо, як в активній програмі"},
            "new_exercise": {"type": "string", "description": "Назва нової вправи українською (з бібліотеки, якщо є)"},
            "sets": {"type": "integer"},
            "reps_min": {"type": "integer"},
            "reps_max": {"type": "integer"},
            "rest_sec": {"type": "integer"},
            "reason": {"type": "string", "description": "Коротко: чому ця заміна підходить"}
          }
        }
      },
      {
        "name": "log_food",
        "description": "Запропонувати додати їжу в щоденник харчування користувача на сьогодні. Застосунок покаже картку з кнопкою «Додати».",
        "strict": true,
        "input_schema": {
          "type": "object",
          "additionalProperties": false,
          "required": ["meal", "items"],
          "properties": {
            "meal": {"type": "string", "enum": ["breakfast", "lunch", "dinner", "snack"]},
            "items": {
              "type": "array",
              "items": {
                "type": "object",
                "additionalProperties": false,
                "required": ["name", "grams", "kcal_per_100g", "protein_per_100g", "fat_per_100g", "carbs_per_100g"],
                "properties": {
                  "name": {"type": "string"},
                  "grams": {"type": "number"},
                  "kcal_per_100g": {"type": "number"},
                  "protein_per_100g": {"type": "number"},
                  "fat_per_100g": {"type": "number"},
                  "carbs_per_100g": {"type": "number"}
                }
              }
            }
          }
        }
      }
    ]
    """

    static var chatTools: [[String: Any]] {
        JSONTools.parse(chatToolsJSON) as? [[String: Any]] ?? []
    }
}
