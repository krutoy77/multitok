import Charts
import SwiftUI

struct ProgressHomeView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @State var showAddWeight = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    weightCard.cardScrollEffect()
                    nutritionCard.cardScrollEffect()
                    statsRow
                    strengthCard.cardScrollEffect()
                    Button {
                        router.ask("Проаналізуй мій прогрес: вагу, харчування за останній тиждень і тренування. Що йде добре, а що варто змінити?")
                    } label: {
                        Label("Розбір прогресу від помічника", systemImage: "sparkles")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .primaryButton()
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
            }
            .background(AppBackground())
            .navigationTitle("Прогрес")
            .sheet(isPresented: $showAddWeight) {
                AddWeightSheet()
                    .environmentObject(store)
                    .presentationDetents([.medium])
            }
        }
    }

    // MARK: Вага

    private var weightCard: some View {
        let recent = store.sortedWeights.filter { $0.day >= DayKey.shift(DayKey.today, days: -60) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                IconBadge(systemImage: "scalemass.fill", color: .blue, size: 34)
                Text("Вага").font(.headline)
                Spacer()
                Button {
                    showAddWeight = true
                } label: {
                    Image(systemName: "plus").font(.headline).frame(width: 28, height: 28)
                }
                .secondaryButton()
                .buttonBorderShape(.circle)
            }
            if let current = store.currentWeight {
                NavigationLink {
                    WeightView()
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Fmt.one(current)) кг")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: current))
                                .animation(.snappy, value: current)
                            if let change = store.weightChange(days: 30) {
                                Text(ProgressHomeView.signed(change) + " кг за 30 днів")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.blue.opacity(0.12), in: Capsule())
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        if recent.count >= 2 {
                            WeightChart(entries: recent, target: nil)
                                .frame(height: 120)
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text("Додайте вагу, щоб бачити динаміку і точну норму калорій.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard()
    }

    // MARK: Харчування

    private var nutritionCard: some View {
        let days = (0..<7).reversed().map { DayKey.shift(DayKey.today, days: -$0) }
        let points = days.map { DayPoint(day: $0, totals: store.totals(day: $0)) }
        let logged = points.filter { $0.totals.kcal > 0 }
        let goal = store.goals
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                IconBadge(systemImage: "flame.fill", color: .orange, size: 34)
                Text("Калорії за 7 днів").font(.headline)
                Spacer()
            }
            NutritionWeekChart(points: points, goal: goal.kcal)
                .frame(height: 170)
            if logged.isEmpty {
                Text("Записуйте їжу в щоденник — тут з'явиться статистика.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let avg = logged.reduce(Nutrients.zero) { $0 + $1.totals }.scaled(1 / Double(logged.count))
                HStack(spacing: 0) {
                    statCell(Fmt.int(avg.kcal), "ккал/день", MacroColor.kcal)
                    statCell(Fmt.int(avg.protein), "білки, г", MacroColor.protein)
                    statCell(Fmt.int(avg.fat), "жири, г", MacroColor.fat)
                    statCell(Fmt.int(avg.carbs), "вуглев., г", MacroColor.carbs)
                }
                Text("Ціль: \(Fmt.int(goal.kcal)) ккал · білки \(Fmt.int(goal.protein)) г")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard()
    }

    private func statCell(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit().foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Тренування

    private var statsRow: some View {
        let sessions = store.finishedSessions
        let calendar = Calendar.current
        let now = Date()
        let week = sessions.filter { calendar.isDate($0.startedAt, equalTo: now, toGranularity: .weekOfYear) }
        let month = sessions.filter { calendar.isDate($0.startedAt, equalTo: now, toGranularity: .month) }
        let tonnage = month.reduce(0.0) { $0 + $1.volume }
        return HStack(spacing: 10) {
            statTile("\(week.count)", "трен. за тиждень", "calendar", .green)
            statTile("\(month.count)", "за місяць", "calendar.badge.checkmark", .teal)
            statTile(tonnage >= 1000 ? Fmt.one(tonnage / 1000) + " т" : Fmt.int(tonnage) + " кг", "тоннаж/міс", "scalemass", .purple)
        }
    }

    private func statTile(_ value: String, _ label: String, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .glassCard(cornerRadius: 20)
    }

    private var strengthCard: some View {
        let ids = Array(store.performedExerciseIds().prefix(10))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                IconBadge(systemImage: "chart.line.uptrend.xyaxis", color: .red, size: 34)
                Text("Силові показники").font(.headline)
                Spacer()
            }
            if ids.isEmpty {
                Text("Завершіть перше тренування — тут з'являться ваші показники по вправах.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(ids, id: \.self) { id in
                NavigationLink {
                    ExerciseDetailView(exercise: store.exercise(id))
                } label: {
                    HStack(spacing: 10) {
                        ExerciseThumb(exercise: store.exercise(id), width: 48, height: 36)
                        StrengthRow(name: store.exerciseName(id), points: store.history(of: id))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if id != ids.last {
                    Divider()
                }
            }
        }
        .padding(16)
        .glassCard()
    }
}

extension ProgressHomeView {
    static func signed(_ value: Double) -> String {
        (value > 0 ? "+" : "") + Fmt.one(value)
    }
}

struct DayPoint: Identifiable {
    let day: String
    let totals: Nutrients
    var id: String { day }
}

struct NutritionWeekChart: View {
    let points: [DayPoint]
    let goal: Double

    var body: some View {
        Chart {
            ForEach(points) { point in
                BarMark(x: .value("День", DayKey.weekday(point.day)), y: .value("ккал", point.totals.kcal))
                    .foregroundStyle(
                        LinearGradient(colors: point.totals.kcal > goal * 1.05 ? [Color.orange, Color.red]
                                                                                 : [Color.mint, Theme.green],
                                       startPoint: .bottom, endPoint: .top)
                    )
                    .cornerRadius(6)
            }
            if goal > 0 {
                RuleMark(y: .value("Ціль", goal))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
    }
}

struct StrengthRow: View {
    let name: String
    let points: [ExercisePoint]

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let last = points.last {
                    Text("Останнє: \(last.bestSet)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if points.count >= 2, let first = points.first, let last = points.last, first.e1rm > 0 {
                let diff = last.e1rm - first.e1rm
                Text(ProgressHomeView.signed(diff) + " кг")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(diff >= 0 ? Color.green : Color.orange)
            }
        }
    }
}

// MARK: - Вага

enum WeightRange: String, CaseIterable, Identifiable {
    case month, quarter, year, all
    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: return "30 дн"
        case .quarter: return "90 дн"
        case .year: return "Рік"
        case .all: return "Усе"
        }
    }

    var days: Int? {
        switch self {
        case .month: return 30
        case .quarter: return 90
        case .year: return 365
        case .all: return nil
        }
    }
}

struct WeightView: View {
    @EnvironmentObject var store: AppStore
    @State var range: WeightRange = .quarter
    @State var showAdd = false

    private var points: [WeightEntry] {
        guard let days = range.days else { return store.sortedWeights }
        let from = DayKey.shift(DayKey.today, days: -days)
        return store.sortedWeights.filter { $0.day >= from }
    }

    var body: some View {
        let target = store.data.profile.targetWeight
        let descending = Array(store.sortedWeights.reversed())
        List {
            Section {
                Picker("Період", selection: $range) {
                    ForEach(WeightRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if points.isEmpty {
                    Text("Немає записів за цей період.").foregroundStyle(.secondary)
                } else {
                    WeightChart(entries: points, target: target > 0 ? target : nil)
                        .frame(height: 220)
                        .padding(.vertical, 6)
                }
                if let current = store.currentWeight {
                    LabeledContent("Зараз", value: "\(Fmt.one(current)) кг")
                    if target > 0 {
                        LabeledContent("До цілі", value: "\(Fmt.one(abs(current - target))) кг")
                    }
                    let heightM = store.data.profile.heightCm / 100
                    if heightM > 0 {
                        LabeledContent("Індекс маси тіла", value: Fmt.one(current / (heightM * heightM)))
                    }
                }
            }
            Section("Записи") {
                ForEach(descending) { entry in
                    HStack {
                        Text(DayKey.pretty(entry.day))
                        Spacer()
                        Text("\(Fmt.one(entry.kg)) кг").monospacedDigit()
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { descending[$0].id }
                    ids.forEach { store.deleteWeight(id: $0) }
                }
            }
        }
        .appBackground()
        .navigationTitle("Вага")
        .toolbar {
            Button {
                showAdd = true
            } label: {
                Image(systemName: "plus")
            }
        }
        .sheet(isPresented: $showAdd) {
            AddWeightSheet()
                .environmentObject(store)
                .presentationDetents([.medium])
        }
    }
}

struct WeightChart: View {
    let entries: [WeightEntry]
    var target: Double? = nil

    var body: some View {
        let values = entries.map(\.kg) + (target.map { [$0] } ?? [])
        let low = (values.min() ?? 0) - 1
        let high = (values.max() ?? 1) + 1
        Chart {
            ForEach(entries) { entry in
                LineMark(x: .value("Дата", DayKey.date(entry.day)), y: .value("Вага", entry.kg))
                    .interpolationMethod(.catmullRom)
                PointMark(x: .value("Дата", DayKey.date(entry.day)), y: .value("Вага", entry.kg))
                    .symbolSize(18)
            }
            if let target {
                RuleMark(y: .value("Ціль", target))
                    .foregroundStyle(Color.green)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
        }
        .chartYScale(domain: low...high)
    }
}

struct AddWeightSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State var date = Date()
    @State var kg: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Дата", selection: $date, in: ...Date(), displayedComponents: .date)
                HStack {
                    Text("Вага")
                    Spacer()
                    DecimalField(placeholder: "0", value: $kg)
                        .multilineTextAlignment(.trailing)
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: 120)
                    Text("кг").foregroundStyle(.secondary)
                }
            }
            .appBackground()
            .navigationTitle("Вага")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Скасувати") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") {
                        store.setWeight(kg, day: DayKey.key(date))
                        dismiss()
                    }
                    .disabled(kg <= 0)
                }
            }
            .onAppear {
                if kg == 0 { kg = store.currentWeight ?? 0 }
            }
        }
    }
}
