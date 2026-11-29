import Foundation
import WebKit

/// Один акаунт = один окремий контейнер з cookies (WKWebsiteDataStore з цим id).
struct Account: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    /// true = відкривати комп'ютерну версію сайту (краще для завантаження відео)
    var desktopMode: Bool = false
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
        // Режим (мобільний/комп'ютерний) задається при створенні WebView — перестворюємо його.
        if old.desktopMode != account.desktopMode {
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
