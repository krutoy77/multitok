import SwiftUI
import UniformTypeIdentifiers

struct ProfileView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var sync: SyncService
    @AppStorage(AIModel.storageKey) var modelRaw = AIModel.opus.rawValue
    @State var apiKeyInput = ""
    @State var showAddWeight = false
    @State var exportURL: URL? = nil
    @State var showExport = false
    @State var showImport = false
    @State var message: String? = nil
    @State var showReset = false
    @State var checking = false
    @State var checkResult: String? = nil
    @State var checkOK = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                personalSection
                goalsSection
                aiSection
                dataSection
                aboutSection
            }
            .appBackground()
            .navigationTitle("Профіль")
            .keyboardDoneButton()
            .sheet(isPresented: $showAddWeight) {
                AddWeightSheet()
                    .environmentObject(store)
                    .presentationDetents([.medium])
            }
            .sheet(isPresented: $showExport) {
                if let exportURL {
                    ActivityView(items: [exportURL])
                }
            }
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
                importBackup(result)
            }
            .alert("Forma", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .confirmationDialog(sync.isSignedIn ? "Видалити всі дані? Вони зникнуть і на інших пристроях цього акаунта." : "Видалити всі дані? Це не можна скасувати.",
                                isPresented: $showReset, titleVisibility: .visible) {
                Button("Видалити все", role: .destructive) { store.resetAll() }
            }
        }
    }

    // MARK: Акаунт

    private var accountSection: some View {
        Section {
            NavigationLink {
                AccountView()
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemImage: sync.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle",
                              color: sync.isSignedIn ? Theme.green : .gray, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sync.email ?? "Увійти в акаунт").font(.headline)
                        Text(sync.isSignedIn ? syncLine : "Синхронізація між пристроями")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var syncLine: String {
        switch sync.status {
        case .syncing: return "Синхронізую…"
        case .done(let date): return "Синхронізовано " + date.formatted(.relative(presentation: .named).locale(Locale(identifier: "uk_UA")))
        case .failed: return "Помилка синхронізації — відкрийте для деталей"
        case .idle: return "Синхронізація увімкнена"
        }
    }

    // MARK: Особисті дані

    private var personalSection: some View {
        Section {
            Picker("Стать", selection: $store.data.profile.sex) {
                ForEach(Sex.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper("Вік: \(store.data.profile.age)", value: $store.data.profile.age, in: 12...90)
            NumberRow(title: "Зріст", value: $store.data.profile.heightCm, unit: "см")
            HStack {
                Text("Поточна вага")
                Spacer()
                if let weight = store.currentWeight {
                    Text("\(Fmt.one(weight)) кг").monospacedDigit()
                } else {
                    Text("не вказано").foregroundStyle(.secondary)
                }
                Button("Записати") { showAddWeight = true }
                    .buttonStyle(.bordered)
            }
            NumberRow(title: "Цільова вага", value: $store.data.profile.targetWeight, unit: "кг")
            Picker("Активність", selection: $store.data.profile.activity) {
                ForEach(Activity.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.navigationLink)
            Picker("Мета", selection: $store.data.profile.goal) {
                ForEach(Goal.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Про вас")
        }
    }

    // MARK: Норми

    private var goalsSection: some View {
        let goals = store.goals
        return Section {
            LabeledContent("Базовий обмін (BMR)", value: "\(Fmt.int(goals.bmr)) ккал")
            LabeledContent("Витрата за день (TDEE)", value: "\(Fmt.int(goals.tdee)) ккал")
            LabeledContent("Ціль на день", value: "\(Fmt.int(goals.kcal)) ккал")
            LabeledContent("Білки / жири / вуглеводи", value: "\(Fmt.int(goals.protein)) / \(Fmt.int(goals.fat)) / \(Fmt.int(goals.carbs)) г")
            Toggle("Задати норми вручну", isOn: $store.data.profile.useCustomGoals)
            if store.data.profile.useCustomGoals {
                NumberRow(title: "Калорії", value: $store.data.profile.customKcal, unit: "ккал")
                NumberRow(title: "Білки", value: $store.data.profile.customProtein, unit: "г")
                NumberRow(title: "Жири", value: $store.data.profile.customFat, unit: "г")
                NumberRow(title: "Вуглеводи", value: $store.data.profile.customCarbs, unit: "г")
            }
        } header: {
            Text("Денна норма КБЖУ")
        } footer: {
            Text("Розрахунок за формулою Міффліна — Сан-Жеора з урахуванням активності й мети. Порожні поля в ручному режимі рахуються автоматично.")
        }
    }

    // MARK: ШІ

    private var aiSection: some View {
        Section {
            if router.hasAIKey {
                Label("Ключ збережено на цьому iPhone", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Button {
                    Task { await checkKey() }
                } label: {
                    HStack {
                        Label("Перевірити підключення", systemImage: "antenna.radiowaves.left.and.right")
                        if checking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(checking)
                if let checkResult {
                    Text(checkResult)
                        .font(.footnote)
                        .foregroundStyle(checkOK ? Color.green : Color.red)
                }
                Button("Видалити ключ", role: .destructive) {
                    SecureStore.delete(Claude.keychainKey)
                    checkResult = nil
                    router.refreshKey()
                }
            } else {
                SecureField("Вставте ключ sk-ant-…", text: $apiKeyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Зберегти ключ") {
                    SecureStore.set(apiKeyInput.trimmed, for: Claude.keychainKey)
                    apiKeyInput = ""
                    router.refreshKey()
                    Task { await checkKey() }
                }
                .disabled(apiKeyInput.trimmed.isEmpty)
            }
            Picker("Модель", selection: $modelRaw) {
                ForEach(AIModel.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.navigationLink)
            if let url = URL(string: "https://console.anthropic.com/settings/keys") {
                Link(destination: url) {
                    Label("Отримати ключ на console.anthropic.com", systemImage: "arrow.up.right.square")
                }
            }
        } header: {
            Text("Помічник ШІ (Claude)")
        } footer: {
            Text("Помічник, оцінка страв за фото й пояснення техніки працюють через Claude API. Ключ створюється в Anthropic Console (API Keys), оплата — за використання з вашого балансу. Ключ зберігається лише на цьому iPhone.")
        }
    }

    // MARK: Дані

    private var dataSection: some View {
        Section {
            Button {
                exportURL = store.makeBackupFile()
                if exportURL != nil {
                    showExport = true
                } else {
                    message = "Не вдалося створити файл резервної копії."
                }
            } label: {
                Label("Експортувати резервну копію", systemImage: "square.and.arrow.up")
            }
            Button {
                showImport = true
            } label: {
                Label("Відновити з резервної копії", systemImage: "square.and.arrow.down")
            }
            Button(role: .destructive) {
                showReset = true
            } label: {
                Label("Видалити всі дані", systemImage: "trash")
            }
        } header: {
            Text("Дані")
        } footer: {
            Text("Усі дані зберігаються лише на телефоні. Робіть резервну копію (напр. у «Файли» чи iCloud Drive) перед перевстановленням застосунку.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Версія", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
            Text("Значення КБЖУ орієнтовні. Поради помічника не замінюють консультацію лікаря чи дієтолога.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func checkKey() async {
        checking = true
        checkResult = nil
        defer { checking = false }
        do {
            let reply = try await Claude.checkConnection()
            checkOK = true
            checkResult = "Працює ✓ " + reply
        } catch {
            checkOK = false
            checkResult = error.localizedDescription
        }
    }

    private func importBackup(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let raw = try Data(contentsOf: url)
                try store.importBackup(raw)
                message = "Дані відновлено."
            } catch {
                message = "Не вдалося відновити: \(error.localizedDescription)"
            }
        case .failure(let error):
            message = "Не вдалося відкрити файл: \(error.localizedDescription)"
        }
    }
}
