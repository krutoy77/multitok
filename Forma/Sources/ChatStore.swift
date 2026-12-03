import Foundation

struct ChatCard: Codable, Identifiable, Hashable {
    var id = UUID()
    var program: ProposedProgram? = nil
    var food: ProposedFood? = nil
    var replacement: ProposedReplacement? = nil
    var applied = false

    /// Як картка виглядає в історії для моделі.
    var summaryLine: String {
        if let program {
            return "\n[Показано картку програми «\(program.name)»" + (applied ? ", користувач її зберіг]" : "]")
        }
        if let food {
            let names = food.items.map(\.name).joined(separator: ", ")
            return "\n[Показано картку для щоденника: \(names)" + (applied ? ", користувач додав]" : "]")
        }
        if let replacement {
            return "\n[Показано картку заміни «\(replacement.oldExercise)» → «\(replacement.newExercise)»" + (applied ? ", користувач замінив]" : "]")
        }
        return ""
    }
}

struct ChatMessage: Codable, Identifiable, Hashable {
    enum Role: String, Codable {
        case user, assistant
    }

    var id = UUID()
    var role: Role
    var text: String
    var imageJPEG: Data? = nil
    var cards: [ChatCard] = []
    var date = Date()
    var isError = false
}

@MainActor
final class ChatStore: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isSending = false

    private let fileURL: URL

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = dir.appendingPathComponent("forma-chat.json")
        if let raw = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([ChatMessage].self, from: raw) {
            messages = saved
        }
    }

    private func save() {
        // Зберігаємо останні 200 повідомлень, щоб файл не розростався.
        let tail = Array(messages.suffix(200))
        if let raw = try? JSONEncoder().encode(tail) {
            try? raw.write(to: fileURL, options: .atomic)
        }
    }

    func clear() {
        messages = []
        save()
    }

    func markApplied(cardId: UUID, in messageId: UUID) {
        guard let m = messages.firstIndex(where: { $0.id == messageId }),
              let c = messages[m].cards.firstIndex(where: { $0.id == cardId }) else { return }
        messages[m].cards[c].applied = true
        save()
    }

    func send(text: String, imageJPEG: Data?, store: AppStore) async {
        guard !isSending else { return }
        var question = text.trimmed
        guard !question.isEmpty || imageJPEG != nil else { return }
        if question.isEmpty { question = "Що на фото? Якщо це їжа — оціни КБЖУ." }

        messages.append(ChatMessage(role: .user, text: question, imageJPEG: imageJPEG))
        save()
        isSending = true
        defer { isSending = false }

        var cards: [ChatCard] = []
        do {
            let system = Prompts.chatSystem + "\n\n" + store.aiContext()
            let reply = try await Claude.runChat(system: system, history: apiHistory(), tools: Prompts.chatTools + [Claude.webSearchTool(maxUses: 5)]) { name, input in
                switch name {
                case "propose_workout_program":
                    guard let program = JSONTools.decode(ProposedProgram.self, from: input) else {
                        return "Некоректна структура програми. Перевір поля й спробуй ще раз."
                    }
                    guard !program.days.isEmpty, program.days.contains(where: { !$0.exercises.isEmpty }) else {
                        return "У програмі немає жодної вправи."
                    }
                    cards.append(ChatCard(program: program))
                    return nil
                case "replace_exercise":
                    guard let replacement = JSONTools.decode(ProposedReplacement.self, from: input) else {
                        return "Некоректні дані заміни."
                    }
                    cards.append(ChatCard(replacement: replacement))
                    return nil
                case "log_food":
                    guard let food = JSONTools.decode(ProposedFood.self, from: input), !food.items.isEmpty else {
                        return "Некоректний список продуктів."
                    }
                    cards.append(ChatCard(food: food))
                    return nil
                default:
                    return "Невідомий інструмент \(name)."
                }
            }
            var answer = reply
            if answer.isEmpty { answer = cards.isEmpty ? "Не вдалося отримати відповідь. Спробуйте ще раз." : "Ось моя пропозиція:" }
            messages.append(ChatMessage(role: .assistant, text: answer, cards: cards))
        } catch {
            messages.append(ChatMessage(role: .assistant, text: error.localizedDescription, cards: cards, isError: true))
        }
        save()
    }

    /// Історія для API: лише текст (+ фото в останньому запитанні), без блоків міркувань.
    private func apiHistory() -> [[String: Any]] {
        let recent = messages.filter { !$0.isError }.suffix(30)
        let lastUserId = messages.last(where: { $0.role == .user })?.id
        var result: [[String: Any]] = []

        for message in recent {
            var text = message.text
            if message.role == .assistant {
                for card in message.cards { text += card.summaryLine }
            }
            var blocks: [[String: Any]] = []
            if message.role == .user, let image = message.imageJPEG {
                if message.id == lastUserId {
                    blocks.append([
                        "type": "image",
                        "source": ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]
                    ])
                } else {
                    text = "[раніше надіслане фото] " + text
                }
            }
            if text.trimmed.isEmpty { text = "…" }
            blocks.append(["type": "text", "text": text])

            let role = message.role.rawValue
            if let last = result.last,
               (last["role"] as? String) == role,
               var merged = last["content"] as? [[String: Any]] {
                merged.append(contentsOf: blocks)
                result[result.count - 1]["content"] = merged
            } else {
                result.append(["role": role, "content": blocks])
            }
        }

        while let first = result.first, (first["role"] as? String) != "user" {
            result.removeFirst()
        }
        return result
    }
}
