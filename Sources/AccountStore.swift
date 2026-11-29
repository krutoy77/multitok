import Foundation
import WebKit

/// Яку версію tiktok.com показувати в акаунті.
enum SiteMode: String, Codable, CaseIterable, Identifiable {
    /// Комп'ютерна версія, розкладена під ширину телефона. TikTok не обриває стрічку
    /// і не вимагає ставити застосунок.
    case desktopFit
    /// Комп'ютерна версія як на ноутбуці: дрібно, але можна збільшувати пальцями.
    case desktopFull
    /// Мобільна версія: після кількох відео TikTok постійно просить скачати застосунок.
    case mobile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .desktopFit: return "Комп'ютерна під екран"
        case .desktopFull: return "Комп'ютерна повна"
        case .mobile: return "Мобільна"
        }
    }
}

/// Один акаунт = один окремий контейнер з cookies (WKWebsiteDataStore з цим id).
struct Account: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var mode: SiteMode

    init(id: UUID = UUID(), name: String, mode: SiteMode = .desktopFit) {
        self.id = id
        self.name = name
        self.mode = mode
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, mode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        // В акаунтах з версії 1.0 поля mode ще немає (було desktopMode) —
        // переводимо їх на нову типову версію, бо мобільна виявилась непридатною.
        mode = (try? c.decodeIfPresent(SiteMode.self, forKey: .mode)) ?? .desktopFit
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(mode, forKey: .mode)
    }
}

@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [Account] = [] {
        didSet { save() }
    }

    private let key = "accounts_v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Account].self, from: data) {
            accounts = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func add(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        accounts.append(Account(name: trimmed.isEmpty ? "Акаунт \(accounts.count + 1)" : trimmed))
    }

    func update(_ account: Account) {
        guard let i = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let old = accounts[i]
        accounts[i] = account
        // Версія сайту задається при створенні WebView — перестворюємо його.
        if old.mode != account.mode {
            WebViewPool.shared.drop(account.id)
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        accounts.move(fromOffsets: source, toOffset: destination)
    }

    /// Видаляє акаунт разом з усіма його даними (логін, cookies, кеш).
    func delete(_ account: Account) {
        accounts.removeAll { $0.id == account.id }
        WebViewPool.shared.drop(account.id)
        let id = account.id
        Task {
            // Даємо WebView звільнитися, інакше сховище ще «зайняте».
            try? await Task.sleep(nanoseconds: 800_000_000)
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
    }
}
