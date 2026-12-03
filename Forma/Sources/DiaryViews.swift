import SwiftUI

// MARK: - Щоденник

/// Що відкрити одразу при додаванні їжі.
enum AddFoodStart {
    case search, ai, scanner
}

struct AddFoodRequest: Identifiable {
    let id = UUID()
    let meal: Meal
    let start: AddFoodStart
}

struct DiaryView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @State var day = DayKey.today
    @State var addRequest: AddFoodRequest? = nil
    @State var editing: DiaryEntry? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DaySummaryCard(totals: store.totals(day: day), goals: store.goals)
                        .cardScrollEffect()
                    if store.currentWeight == nil {
                        setupCard
                    }
                    quickActions
                    ForEach(Meal.allCases) { meal in
                        MealCard(
                            meal: meal,
                            entries: store.entries(day: day, meal: meal),
                            total: store.totals(day: day, meal: meal),
                            onAdd: { addRequest = AddFoodRequest(meal: meal, start: .search) },
                            onEdit: { editing = $0 },
                            onDelete: { entry in
                                withAnimation(.snappy) { store.deleteEntry(id: entry.id) }
                            }
                        )
                        .cardScrollEffect()
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
                .id(day)
                .transition(.opacity)
            }
            .background(AppBackground())
            .navigationTitle(DayKey.pretty(day))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        changeDay(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    if day != DayKey.today {
                        Button("Сьогодні") {
                            withAnimation(.snappy) { day = DayKey.today }
                        }
                    }
                    Button {
                        changeDay(1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                }
            }
            .sheet(item: $addRequest) { request in
                AddFoodView(day: day, meal: request.meal, start: request.start)
                    .environmentObject(store)
                    .environmentObject(router)
            }
            .sheet(item: $editing) { entry in
                EditEntryView(entry: entry)
                    .environmentObject(store)
            }
        }
    }

    private func changeDay(_ delta: Int) {
        withAnimation(.snappy) { day = DayKey.shift(day, days: delta) }
    }

    private var setupCard: some View {
        Button {
            router.tab = .profile
        } label: {
            HStack(spacing: 12) {
                IconBadge(systemImage: "person.crop.circle.badge.exclamationmark", color: .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Заповніть профіль").font(.headline)
                    Text("Внесіть вагу, зріст і мету — розрахую вашу норму КБЖУ.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16)
            .glassCard(tint: .orange)
        }
        .buttonStyle(.plain)
    }

    private var quickActions: some View {
        HStack(spacing: 10) {
            quickButton("Фото їжі", "camera.viewfinder", .ai)
            quickButton("Штрихкод", "barcode.viewfinder", .scanner)
            quickButton("Пошук", "magnifyingglass", .search)
        }
    }

    private func quickButton(_ title: String, _ icon: String, _ start: AddFoodStart) -> some View {
        Button {
            addRequest = AddFoodRequest(meal: Meal.forNow, start: start)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .glassCard(cornerRadius: 20)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.green)
    }
}

struct MealCard: View {
    let meal: Meal
    let entries: [DiaryEntry]
    let total: Nutrients
    var onAdd: () -> Void
    var onEdit: (DiaryEntry) -> Void
    var onDelete: (DiaryEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconBadge(systemImage: meal.icon, color: meal.color, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(meal.title).font(.headline)
                    Text(total.kcal > 0 ? "\(Fmt.int(total.kcal)) ккал" : "Ще нічого не додано")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: total.kcal))
                        .animation(.snappy, value: total.kcal)
                }
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.headline)
                        .frame(width: 30, height: 30)
                }
                .secondaryButton()
                .buttonBorderShape(.circle)
                .tint(meal.color)
            }
            ForEach(entries) { entry in
                Button {
                    onEdit(entry)
                } label: {
                    EntryRow(entry: entry)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Змінити", systemImage: "pencil") { onEdit(entry) }
                    Button("Видалити", systemImage: "trash", role: .destructive) { onDelete(entry) }
                }
                .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity),
                                        removal: .opacity.combined(with: .move(edge: .leading))))
            }
        }
        .padding(16)
        .glassCard()
        .animation(.snappy, value: entries.map(\.id))
    }
}

struct EntryRow: View {
    let entry: DiaryEntry

    private var detail: String {
        let t = entry.total
        let macros = "Б \(Fmt.one(t.protein)) · Ж \(Fmt.one(t.fat)) · В \(Fmt.one(t.carbs))"
        if entry.isQuick { return macros }
        return "\(Fmt.int(entry.grams)) г · " + macros
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).lineLimit(2)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let rating = entry.rating {
                RatingBadge(rating: rating)
            }
            Text(Fmt.int(entry.total.kcal))
                .font(.body.weight(.semibold))
                .monospacedDigit()
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Редагування запису

struct EditEntryView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State var entry: DiaryEntry

    init(entry: DiaryEntry) {
        _entry = State(initialValue: entry)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Продукт") {
                    TextField("Назва", text: $entry.name)
                    Picker("Прийом їжі", selection: $entry.meal) {
                        ForEach(Meal.allCases) { Text($0.title).tag($0) }
                    }
                }
                if entry.isQuick {
                    Section("Значення на порцію") {
                        NumberRow(title: "Калорії", value: $entry.per100.kcal, unit: "ккал")
                        NumberRow(title: "Білки", value: $entry.per100.protein, unit: "г")
                        NumberRow(title: "Жири", value: $entry.per100.fat, unit: "г")
                        NumberRow(title: "Вуглеводи", value: $entry.per100.carbs, unit: "г")
                    }
                } else {
                    Section("Кількість") {
                        NumberRow(title: "Вага порції", value: $entry.grams, unit: "г")
                    }
                    Section("На 100 г") {
                        NumberRow(title: "Калорії", value: $entry.per100.kcal, unit: "ккал")
                        NumberRow(title: "Білки", value: $entry.per100.protein, unit: "г")
                        NumberRow(title: "Жири", value: $entry.per100.fat, unit: "г")
                        NumberRow(title: "Вуглеводи", value: $entry.per100.carbs, unit: "г")
                    }
                }
                Section("Разом") {
                    NutrientsSummary(nutrients: entry.total)
                }
                Section {
                    AIRatingSection(name: entry.name, per100: entry.isQuick ? entry.per100.scaled(1) : entry.per100,
                                    grams: entry.isQuick ? nil : entry.grams, rating: $entry.rating)
                }
                Section {
                    Button("Додати ще раз на сьогодні") {
                        var copy = entry
                        copy.id = UUID()
                        copy.day = DayKey.today
                        copy.createdAt = Date()
                        store.addEntry(copy)
                        dismiss()
                    }
                    Button("Видалити запис", role: .destructive) {
                        store.deleteEntry(id: entry.id)
                        dismiss()
                    }
                }
            }
            .appBackground()
            .navigationTitle("Запис")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Скасувати") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") {
                        store.updateEntry(entry)
                        dismiss()
                    }
                    .bold()
                }
            }
            .keyboardDoneButton()
        }
    }
}

// MARK: - Додавання їжі

enum AddFoodRoute: Hashable {
    case amount(FoodItem)
    case ai
    case custom(String?)
    case quick
}

struct AddFoodView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) var dismiss

    let day: String
    @State var meal: Meal
    @State var path: [AddFoodRoute] = []
    @State var query = ""
    @State var onlineResults: [FoodItem] = []
    @State var onlineQuery = ""
    @State var onlineLoading = false
    @State var onlineError: String? = nil
    @State var showScanner = false
    @State var lookingUp = false
    @State var scanMessage: String? = nil
    @State var lastScannedCode: String? = nil
    @State var aiResults: [FoodItem] = []
    @State var aiQuery = ""
    @State var aiLoading = false
    @State var aiError: String? = nil

    let start: AddFoodStart
    @State var didStart = false

    init(day: String, meal: Meal, start: AddFoodStart = .search) {
        self.day = day
        self.start = start
        _meal = State(initialValue: meal)
        _path = State(initialValue: start == .ai ? [AddFoodRoute.ai] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                toolsSection
                if query.trimmed.isEmpty {
                    listSection("Нещодавні", store.recentFoods(limit: 25), empty: "Тут з'являться продукти, які ви вже додавали.")
                    if !store.data.customFoods.isEmpty {
                        listSection("Мої продукти", store.data.customFoods, empty: nil)
                    }
                } else {
                    listSection("Знайдено в застосунку", store.searchLocal(query), empty: "Нічого не знайдено локально.")
                    onlineSection
                    aiSearchSection
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Пошук продукту або страви")
            .onSubmit(of: .search) { Task { await searchOnline() } }
            .appBackground()
            .navigationTitle(meal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Menu {
                        Picker("Прийом їжі", selection: $meal) {
                            ForEach(Meal.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(meal.title).font(.headline)
                            Image(systemName: "chevron.down").font(.caption)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationDestination(for: AddFoodRoute.self) { route in
                destination(route)
            }
            .overlay {
                if lookingUp {
                    ProgressView("Шукаю продукт…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .onAppear {
                if start == .scanner && !didStart {
                    didStart = true
                    showScanner = true
                }
            }
            .fullScreenCover(isPresented: $showScanner) {
                BarcodeScannerScreen { code in
                    showScanner = false
                    Task { await lookup(code) }
                }
            }
            .alert("Штрихкод", isPresented: Binding(get: { scanMessage != nil }, set: { if !$0 { scanMessage = nil } })) {
                Button("Створити продукт") { path.append(.custom(lastScannedCode)) }
                Button("Фото / ШІ") { path.append(.ai) }
                Button("Закрити", role: .cancel) {}
            } message: {
                Text(scanMessage ?? "")
            }
        }
    }

    private var toolsSection: some View {
        Section {
            Button {
                showScanner = true
            } label: {
                Label("Сканувати штрихкод", systemImage: "barcode.viewfinder")
            }
            NavigationLink(value: AddFoodRoute.ai) {
                Label("Фото або опис страви (ШІ)", systemImage: "camera.viewfinder")
            }
            NavigationLink(value: AddFoodRoute.custom(nil)) {
                Label("Створити свій продукт", systemImage: "square.and.pencil")
            }
            NavigationLink(value: AddFoodRoute.quick) {
                Label("Швидко додати калорії", systemImage: "bolt")
            }
        }
    }

    @ViewBuilder
    private func listSection(_ title: String, _ items: [FoodItem], empty: String?) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    NavigationLink(value: AddFoodRoute.amount(item)) {
                        FoodRow(item: item)
                    }
                }
            }
        } else if let empty {
            Section(title) {
                Text(empty).foregroundStyle(.secondary).font(.footnote)
            }
        }
    }

    @ViewBuilder
    private var onlineSection: some View {
        Section {
            if onlineLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Шукаю в Open Food Facts…").foregroundStyle(.secondary)
                }
            } else if onlineQuery == query.trimmed && onlineQuery.count > 0 {
                if let onlineError {
                    Text(onlineError).foregroundStyle(.red).font(.footnote)
                } else if onlineResults.isEmpty {
                    Text("В інтернет-базі нічого не знайдено. Спробуйте іншу назву, фото або створіть продукт.")
                        .foregroundStyle(.secondary).font(.footnote)
                } else {
                    ForEach(onlineResults) { item in
                        NavigationLink(value: AddFoodRoute.amount(item)) {
                            FoodRow(item: item)
                        }
                    }
                }
            } else {
                Button {
                    Task { await searchOnline() }
                } label: {
                    Label("Шукати «\(query.trimmed)» в Open Food Facts", systemImage: "globe")
                }
            }
        } header: {
            Text("Інтернет-база продуктів")
        } footer: {
            Text("Open Food Facts — відкрита база товарів зі штрихкодами. Дані вносять користувачі, тож перевіряйте значення.")
        }
    }

    @ViewBuilder
    private var aiSearchSection: some View {
        Section {
            if aiLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("ШІ шукає в інтернеті…").foregroundStyle(.secondary)
                }
            } else if aiQuery == query.trimmed && !aiQuery.isEmpty && (aiError != nil || !aiResults.isEmpty) {
                if let aiError {
                    Text(aiError).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(aiResults) { item in
                    NavigationLink(value: AddFoodRoute.amount(item)) {
                        FoodRow(item: item)
                    }
                }
            } else {
                Button {
                    Task { await searchWithAI() }
                } label: {
                    Label("Знайти «\(query.trimmed)» через ШІ в інтернеті", systemImage: "sparkle.magnifyingglass")
                }
                .disabled(!router.hasAIKey)
            }
        } header: {
            Text("Пошук ШІ в інтернеті")
        } footer: {
            Text(router.hasAIKey
                 ? "Шукають сервери Claude (сайти виробників і магазинів), телефон звертається лише до Anthropic. Кожен пошук трохи коштує з балансу API."
                 : "Потрібен API-ключ Claude у Профілі.")
        }
    }

    private func searchWithAI() async {
        let q = query.trimmed
        guard !q.isEmpty else { return }
        aiLoading = true
        aiError = nil
        aiResults = []
        defer { aiLoading = false }
        do {
            let items = try await Claude.searchProductsOnline(q)
            aiResults = items
            if items.isEmpty { aiError = "ШІ не знайшов надійних даних. Спробуйте уточнити назву або бренд." }
        } catch {
            aiError = error.localizedDescription
        }
        aiQuery = q
    }

    @ViewBuilder
    private func destination(_ route: AddFoodRoute) -> some View {
        switch route {
        case .amount(let food):
            FoodAmountView(food: food, day: day, meal: $meal) { dismiss() }
        case .ai:
            FoodAIView(day: day, meal: $meal, onAdded: { dismiss() }, onProductFound: { item in
                path = [.amount(item)]
            })
        case .custom(let barcode):
            CustomFoodView(barcode: barcode) { item in
                path = [.amount(item)]
            }
        case .quick:
            QuickAddView(day: day, meal: $meal) { dismiss() }
        }
    }

    private func searchOnline() async {
        let q = query.trimmed
        guard q.count >= 2 else { return }
        onlineLoading = true
        onlineError = nil
        defer { onlineLoading = false }
        do {
            onlineResults = try await OpenFoodFacts.search(q)
        } catch {
            onlineResults = []
            onlineError = "Не вдалося з'єднатися з базою продуктів. Перевірте інтернет."
        }
        onlineQuery = q
    }

    private func lookup(_ code: String) async {
        lastScannedCode = code
        if let local = store.data.customFoods.first(where: { $0.barcode == code }) {
            path.append(.amount(local))
            return
        }
        lookingUp = true
        defer { lookingUp = false }
        do {
            if let item = try await OpenFoodFacts.product(barcode: code) {
                path.append(.amount(item))
            } else {
                scanMessage = "Товар зі штрихкодом \(code) не знайдено в базі. Сфотографуйте етикетку з харчовою цінністю — ШІ її прочитає, або створіть продукт вручну (штрихкод збережеться)."
            }
        } catch {
            scanMessage = "Немає з'єднання з базою продуктів. Перевірте інтернет або створіть продукт вручну."
        }
    }
}

// MARK: - Порція

struct FoodAmountView: View {
    @EnvironmentObject var store: AppStore
    let food: FoodItem
    let day: String
    @Binding var meal: Meal
    var onAdded: () -> Void

    @State var grams: Double
    @State var saveToMine = false
    @State var rating: FoodRating? = nil

    init(food: FoodItem, day: String, meal: Binding<Meal>, onAdded: @escaping () -> Void) {
        self.food = food
        self.day = day
        _meal = meal
        self.onAdded = onAdded
        _grams = State(initialValue: food.servingGrams ?? 100)
    }

    private var quickAmounts: [Double] {
        var values: [Double] = [50, 100, 150, 200, 250, 300]
        if let serving = food.servingGrams, serving > 0, !values.contains(serving) {
            values.insert(serving, at: 0)
        }
        return values
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name).font(.headline)
                    if let brand = food.brand, !brand.isEmpty {
                        Text(brand).foregroundStyle(.secondary)
                    }
                    Text("На 100 г: " + food.per100.line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Кількість") {
                HStack {
                    DecimalField(placeholder: "Вага", value: $grams)
                        .font(.title3.weight(.semibold))
                    Text("г").foregroundStyle(.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(quickAmounts, id: \.self) { amount in
                            Button("\(Fmt.int(amount)) г") { grams = amount }
                                .buttonStyle(.bordered)
                                .tint(amount == grams ? Color.green : Color.gray)
                        }
                    }
                }
                Picker("Прийом їжі", selection: $meal) {
                    ForEach(Meal.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("Разом") {
                NutrientsSummary(nutrients: food.per100.scaled(grams / 100))
            }
            Section {
                AIRatingSection(name: food.displayName, per100: food.per100, grams: grams, rating: $rating)
            }
            if food.source == .openFoodFacts || food.source == .ai {
                Section {
                    Toggle("Зберегти в «Мої продукти»", isOn: $saveToMine)
                }
            }
            Section {
                Button {
                    if saveToMine { store.saveCustomFood(food) }
                    store.addFood(food, grams: grams, meal: meal, day: day, rating: rating)
                    onAdded()
                } label: {
                    Text("Додати в щоденник").bold().frame(maxWidth: .infinity)
                }
                .disabled(grams <= 0)
            }
        }
        .appBackground()
        .navigationTitle("Порція")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
    }
}

// MARK: - Свій продукт

struct CustomFoodView: View {
    @EnvironmentObject var store: AppStore
    let barcode: String?
    var onSaved: (FoodItem) -> Void

    @State var name = ""
    @State var brand = ""
    @State var kcal = 0.0
    @State var protein = 0.0
    @State var fat = 0.0
    @State var carbs = 0.0
    @State var serving = 0.0

    var body: some View {
        Form {
            Section("Продукт") {
                TextField("Назва", text: $name)
                TextField("Бренд (необов'язково)", text: $brand)
                if let barcode {
                    LabeledContent("Штрихкод", value: barcode)
                }
            }
            Section {
                NumberRow(title: "Калорії", value: $kcal, unit: "ккал")
                NumberRow(title: "Білки", value: $protein, unit: "г")
                NumberRow(title: "Жири", value: $fat, unit: "г")
                NumberRow(title: "Вуглеводи", value: $carbs, unit: "г")
            } header: {
                Text("Харчова цінність на 100 г")
            } footer: {
                Text("Якщо калорії не вказати, їх буде пораховано з БЖВ (4/9/4 ккал на грам).")
            }
            Section {
                NumberRow(title: "Порція (необов'язково)", value: $serving, unit: "г")
            }
            Section {
                Button {
                    save()
                } label: {
                    Text("Зберегти продукт").bold().frame(maxWidth: .infinity)
                }
                .disabled(name.trimmed.isEmpty)
            }
        }
        .appBackground()
        .navigationTitle("Свій продукт")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
    }

    private func save() {
        let energy = kcal > 0 ? kcal : protein * 4 + fat * 9 + carbs * 4
        let item = FoodItem(name: name.trimmed,
                            brand: brand.trimmed.isEmpty ? nil : brand.trimmed,
                            per100: Nutrients(kcal: energy, protein: protein, fat: fat, carbs: carbs),
                            servingGrams: serving > 0 ? serving : nil,
                            barcode: barcode,
                            source: .custom)
        store.saveCustomFood(item)
        onSaved(item)
    }
}

// MARK: - Швидке додавання

struct QuickAddView: View {
    @EnvironmentObject var store: AppStore
    let day: String
    @Binding var meal: Meal
    var onAdded: () -> Void

    @State var name = ""
    @State var kcal = 0.0
    @State var protein = 0.0
    @State var fat = 0.0
    @State var carbs = 0.0

    var body: some View {
        Form {
            Section {
                TextField("Назва (необов'язково)", text: $name)
                Picker("Прийом їжі", selection: $meal) {
                    ForEach(Meal.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("На всю порцію") {
                NumberRow(title: "Калорії", value: $kcal, unit: "ккал")
                NumberRow(title: "Білки", value: $protein, unit: "г")
                NumberRow(title: "Жири", value: $fat, unit: "г")
                NumberRow(title: "Вуглеводи", value: $carbs, unit: "г")
            }
            Section {
                Button {
                    let energy = kcal > 0 ? kcal : protein * 4 + fat * 9 + carbs * 4
                    let title = name.trimmed.isEmpty ? "Швидке додавання" : name.trimmed
                    store.addEntry(DiaryEntry(day: day, meal: meal, name: title, grams: 100,
                                              per100: Nutrients(kcal: energy, protein: protein, fat: fat, carbs: carbs),
                                              quick: true))
                    onAdded()
                } label: {
                    Text("Додати").bold().frame(maxWidth: .infinity)
                }
                .disabled(kcal <= 0 && protein + fat + carbs <= 0)
            }
        }
        .appBackground()
        .navigationTitle("Швидко")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
    }
}
