import SwiftUI
import WebKit

// MARK: - Список акаунтів

struct AccountListView: View {
    @EnvironmentObject private var store: AccountStore
    @State private var showAdd = false
    @State private var newName = ""
    @State private var editing: Account?
    @State private var pendingDelete: Account?

    var body: some View {
        NavigationStack {
            Group {
                if store.accounts.isEmpty {
                    ContentUnavailableView(
                        "Немає акаунтів",
                        systemImage: "person.2.badge.plus",
                        description: Text("Натисни + і додай перший акаунт. Кожен має окремий логін.")
                    )
                } else {
                    List {
                        ForEach(store.accounts) { account in
                            NavigationLink(value: account) {
                                AccountRow(account: account)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    pendingDelete = account
                                } label: {
                                    Label("Видалити", systemImage: "trash")
                                }
                                Button {
                                    editing = account
                                } label: {
                                    Label("Змінити", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                        }
                        .onMove { store.move(from: $0, to: $1) }
                    }
                }
            }
            .navigationTitle("MultiTok")
            .navigationDestination(for: Account.self) { account in
                AccountWebScreen(account: account)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.accounts.isEmpty { EditButton() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newName = ""
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .alert("Новий акаунт", isPresented: $showAdd) {
                TextField("Назва, напр. Основний", text: $newName)
                Button("Додати") { store.add(name: newName) }
                Button("Скасувати", role: .cancel) {}
            }
            .alert("Видалити акаунт?", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ), presenting: pendingDelete) { account in
                Button("Видалити", role: .destructive) { store.delete(account) }
                Button("Скасувати", role: .cancel) {}
            } message: { account in
                Text("«\(account.name)» і його вхід у TikTok буде стерто з цього телефона. Сам акаунт TikTok не видаляється.")
            }
            .sheet(item: $editing) { account in
                EditAccountSheet(account: account) { store.update($0) }
            }
        }
    }
}

struct AccountRow: View {
    let account: Account

    var body: some View {
        HStack(spacing: 12) {
            Text(String(account.name.prefix(1)).uppercased())
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(color(for: account.id)))
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name).font(.body)
                Text(account.mode.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func color(for id: UUID) -> Color {
        let colors: [Color] = [.pink, .purple, .blue, .teal, .orange, .red, .indigo, .green]
        // Беремо байт з самого UUID, щоб колір не мінявся між запусками.
        return colors[Int(id.uuid.0) % colors.count]
    }
}

struct EditAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var account: Account
    let onSave: (Account) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Назва") {
                    TextField("Назва", text: $account.name)
                }
                Section {
                    Picker("Версія сайту", selection: $account.mode) {
                        ForEach(SiteMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Версія сайту")
                } footer: {
                    Text("«Мобільна» — для TikTok це Safari на iPhone, як і має бути з телефона. Комп'ютерні версії TikTok бачить як Mac; вони можуть знадобитися, наприклад, щоб завантажити відео через TikTok Studio. «Повна» — дрібно, але можна збільшувати двома пальцями.")
                }
            }
            .navigationTitle("Акаунт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Скасувати") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") {
                        onSave(account)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Екран акаунта з TikTok

struct AccountWebScreen: View {
    let account: Account
    @State private var webView: WKWebView?

    var body: some View {
        Group {
            if let webView {
                WebViewContainer(webView: webView)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(account.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    webView?.goBack()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                Menu {
                    Button { open("https://www.tiktok.com/") } label: {
                        Label("Стрічка", systemImage: "house")
                    }
                    Button { open("https://www.tiktok.com/tiktokstudio/upload") } label: {
                        Label("Завантажити відео", systemImage: "plus.app")
                    }
                    Button { open("https://www.tiktok.com/profile") } label: {
                        Label("Мій профіль", systemImage: "person.crop.circle")
                    }
                    Button { webView?.reload() } label: {
                        Label("Оновити", systemImage: "arrow.clockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            webView = WebViewPool.shared.webView(for: account)
        }
    }

    private func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        webView?.load(URLRequest(url: url))
    }
}

/// Вставляє готовий WKWebView з пулу в SwiftUI.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        attach(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if webView.superview !== uiView {
            uiView.subviews.forEach { $0.removeFromSuperview() }
            attach(to: uiView)
        }
    }

    private func attach(to container: UIView) {
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
    }
}
