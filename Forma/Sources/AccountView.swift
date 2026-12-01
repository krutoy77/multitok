import SwiftUI
import UIKit

/// Вхід в акаунт і синхронізація між пристроями (Supabase).
struct AccountView: View {
    @EnvironmentObject var sync: SyncService
    @State var mode = 0
    @State var email = ""
    @State var password = ""
    @State var serverURL = ""
    @State var serverKey = ""
    @State var working = false
    @State var errorText: String? = nil
    @State var infoText: String? = nil
    @State var copied = false
    @State var showSignOut = false

    var body: some View {
        Form {
            header
            if !sync.isConfigured {
                serverSection
            } else if sync.isSignedIn {
                signedInSection
            } else {
                signInSection
            }
            if let errorText {
                Section {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.red)
                        .font(.footnote)
                }
            }
            if let infoText {
                Section {
                    Label(infoText, systemImage: "envelope.badge")
                        .foregroundStyle(Theme.green)
                        .font(.footnote)
                }
            }
            if sync.isConfigured {
                Section {
                    Button("Змінити сервер синхронізації", role: .destructive) {
                        sync.resetServer()
                        serverURL = ""
                        serverKey = ""
                    }
                    .font(.footnote)
                } footer: {
                    Text("Сервер: \(sync.serverURL)")
                }
            }
        }
        .appBackground()
        .navigationTitle("Акаунт")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.snappy, value: sync.isSignedIn)
        .animation(.snappy, value: sync.isConfigured)
        .animation(.snappy, value: errorText)
        .confirmationDialog("Вийти з акаунта? Дані на цьому iPhone залишаться.", isPresented: $showSignOut, titleVisibility: .visible) {
            Button("Вийти", role: .destructive) { sync.signOut() }
        }
    }

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                IconBadge(systemImage: sync.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle",
                          color: sync.isSignedIn ? Theme.green : .gray, size: 52)
                    .symbolEffect(.bounce, value: sync.isSignedIn)
                VStack(alignment: .leading, spacing: 3) {
                    Text(sync.email ?? "Без акаунта").font(.headline)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
            }
            .padding(.vertical, 4)
        } footer: {
            Text("Акаунт синхронізує щоденник, вагу, програми, тренування й власні продукти між вашими пристроями. Ключ ШІ й чат лишаються на кожному пристрої окремо.")
        }
    }

    private var statusText: String {
        guard sync.isSignedIn else { return sync.isConfigured ? "Увійдіть або зареєструйтесь" : "Сервер синхронізації не налаштовано" }
        switch sync.status {
        case .idle: return "Готово до синхронізації"
        case .syncing: return "Синхронізую…"
        case .done(let date): return "Синхронізовано " + date.formatted(.relative(presentation: .named).locale(Locale(identifier: "uk_UA")))
        case .failed(let message): return "Помилка: " + message
        }
    }

    // MARK: Сервер

    private var serverSection: some View {
        Section {
            TextField("Project URL (https://….supabase.co)", text: $serverURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("Publishable / anon key", text: $serverKey, axis: .vertical)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .lineLimit(1...4)
                .font(.footnote.monospaced())
            Button {
                sync.configure(url: serverURL, key: serverKey)
                errorText = nil
            } label: {
                Text("Зберегти").bold().frame(maxWidth: .infinity)
            }
            .primaryButton()
            .disabled(serverURL.trimmed.isEmpty || serverKey.trimmed.isEmpty)
            Button {
                UIPasteboard.general.string = SyncService.setupSQL
                copied = true
            } label: {
                Label(copied ? "SQL скопійовано" : "Скопіювати SQL для Supabase", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        } header: {
            Text("Сервер синхронізації (Supabase)")
        } footer: {
            Text("Один раз: створіть безкоштовний проєкт на supabase.com, у SQL Editor виконайте скопійований SQL, а з Project Settings → API скопіюйте Project URL і publishable (anon) key. На другому пристрої введіть ті самі дані.")
        }
    }

    // MARK: Вхід

    private var signInSection: some View {
        Section {
            Picker("", selection: $mode) {
                Text("Вхід").tag(0)
                Text("Реєстрація").tag(1)
            }
            .pickerStyle(.segmented)
            TextField("Пошта", text: $email)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .textContentType(.username)
            SecureField("Пароль (мінімум 6 символів)", text: $password)
                .textContentType(mode == 0 ? .password : .newPassword)
            Button {
                Task { await submit() }
            } label: {
                HStack {
                    Spacer()
                    if working { ProgressView().padding(.trailing, 6) }
                    Text(mode == 0 ? "Увійти" : "Створити акаунт").bold()
                    Spacer()
                }
            }
            .primaryButton()
            .disabled(working || email.trimmed.isEmpty || password.count < 6)
        } footer: {
            Text("Після входу дані з цього iPhone об'єднаються з даними акаунта — нічого не загубиться.")
        }
    }

    private func submit() async {
        working = true
        errorText = nil
        infoText = nil
        defer { working = false }
        do {
            if mode == 0 {
                try await sync.signIn(email: email, password: password)
            } else {
                let signedIn = try await sync.signUp(email: email, password: password)
                if !signedIn {
                    infoText = "Акаунт створено. Підтвердіть пошту за посиланням з листа, потім увійдіть."
                    mode = 0
                }
            }
            password = ""
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: Увійшли

    private var signedInSection: some View {
        Section {
            Button {
                Task { await sync.syncNow() }
            } label: {
                HStack {
                    Label("Синхронізувати зараз", systemImage: "arrow.triangle.2.circlepath")
                    Spacer()
                    if sync.status == .syncing {
                        ProgressView()
                    }
                }
            }
            .disabled(sync.status == .syncing)
            Button("Вийти з акаунта", role: .destructive) { showSignOut = true }
        } footer: {
            Text("Синхронізація відбувається автоматично: при відкритті застосунку і через кілька секунд після змін.")
        }
    }
}
