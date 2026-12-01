import SwiftUI

// MARK: - Оцінка їжі від ШІ

extension FoodRating {
    var color: Color {
        switch score {
        case 7...: return .green
        case 4...6: return .orange
        default: return .red
        }
    }
}

/// Картка «оцінка ШІ»: бал, плюси (+), мінуси (−) і порада.
struct FoodRatingCard: View {
    let rating: FoodRating
    @State var appeared = false

    private var fraction: CGFloat { CGFloat(min(max(rating.score, 0), 10)) / 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(rating.color.opacity(0.2), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: appeared ? fraction : 0)
                        .stroke(rating.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(rating.score)")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(rating.color)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Оцінка ШІ · \(rating.scoreTitle)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(rating.color)
                    Text(rating.verdict).font(.subheadline.weight(.semibold))
                }
            }
            ForEach(Array(rating.pros.enumerated()), id: \.offset) { _, item in
                Label {
                    Text(item)
                } icon: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(Color.green)
                }
                .font(.subheadline)
            }
            ForEach(Array(rating.cons.enumerated()), id: \.offset) { _, item in
                Label {
                    Text(item)
                } icon: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(Color.red)
                }
                .font(.subheadline)
            }
            if !rating.tip.isEmpty {
                Label {
                    Text(rating.tip)
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Color.yellow)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.1)) { appeared = true }
        }
    }
}

/// Маленький кольоровий бал для рядків щоденника.
struct RatingBadge: View {
    let rating: FoodRating

    var body: some View {
        Text("\(rating.score)")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .frame(minWidth: 20, minHeight: 20)
            .background(rating.color, in: Circle())
    }
}

/// Кнопка «Оцінка ШІ» з завантаженням і готовою карткою.
struct AIRatingSection: View {
    let name: String
    let per100: Nutrients
    let grams: Double?
    @Binding var rating: FoodRating?
    @State var loading = false
    @State var errorText: String? = nil

    var body: some View {
        if let rating {
            FoodRatingCard(rating: rating)
        } else {
            Button {
                Task { await load() }
            } label: {
                HStack(spacing: 8) {
                    if loading {
                        ProgressView()
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(loading ? "Оцінюю…" : "Оцінка ШІ: плюси й мінуси")
                }
            }
            .disabled(loading)
            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            let result = try await Claude.rateFood(name: name, per100: per100, grams: grams)
            withAnimation(.snappy) { rating = result }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Розкладка «чіпів» з переносом рядків

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var width: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - М'язи

struct MuscleChips: View {
    let title: String
    let muscles: [Muscle]
    let strong: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(muscles) { muscle in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(muscle.group.color)
                            .frame(width: 7, height: 7)
                        Text(muscle.title)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(muscle.group.color.opacity(strong ? 0.22 : 0.1), in: Capsule())
                    .foregroundStyle(strong ? Color.primary : Color.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Рекорди

struct RecordsGrid: View {
    let records: AppStore.PersonalRecords

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                cell("Макс. вага", "\(Fmt.one(records.maxWeight)) кг", "× \(records.maxWeightReps) повт.", "trophy.fill", .yellow)
                cell("1ПМ ≈", "\(Fmt.one(records.bestE1RM)) кг", "розрахунок", "bolt.fill", .orange)
            }
            GridRow {
                cell("Макс. повторів", "\(records.maxReps)", "в одному підході", "repeat", .blue)
                cell("Тоннаж", "\(Fmt.int(records.bestVolume)) кг", "найбільший за раз", "scalemass.fill", .purple)
            }
        }
        .padding(.vertical, 4)
    }

    private func cell(_ title: String, _ value: String, _ sub: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(value).font(.headline).monospacedDigit()
            Text(sub).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Швидкий запис підходу з екрана вправи

struct ExerciseQuickLog: View {
    @EnvironmentObject var store: AppStore
    let exercise: Exercise
    @State var weight: Double = 0
    @State var reps: Int = 10
    @State var prefilled = false
    @State var added = 0
    @State var recordFlash = false

    var body: some View {
        let today = store.todayQuickSets(of: exercise.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Вага").frame(width: 70, alignment: .leading)
                Spacer()
                Button {
                    weight = max(0, weight - exercise.equipment.increment)
                } label: {
                    Image(systemName: "minus").frame(width: 26, height: 26)
                }
                .secondaryButton()
                .buttonBorderShape(.circle)
                DecimalField(placeholder: "0", value: $weight)
                    .multilineTextAlignment(.center)
                    .font(.title3.weight(.semibold))
                    .frame(width: 74)
                Button {
                    weight += exercise.equipment.increment
                } label: {
                    Image(systemName: "plus").frame(width: 26, height: 26)
                }
                .secondaryButton()
                .buttonBorderShape(.circle)
                Text("кг").foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Text("Повтори").frame(width: 70, alignment: .leading)
                Spacer()
                Button {
                    reps = max(0, reps - 1)
                } label: {
                    Image(systemName: "minus").frame(width: 26, height: 26)
                }
                .secondaryButton()
                .buttonBorderShape(.circle)
                IntField(placeholder: "0", value: $reps)
                    .multilineTextAlignment(.center)
                    .font(.title3.weight(.semibold))
                    .frame(width: 74)
                Button {
                    reps += 1
                } label: {
                    Image(systemName: "plus").frame(width: 26, height: 26)
                }
                .secondaryButton()
                .buttonBorderShape(.circle)
                Text("раз").foregroundStyle(.secondary)
            }
            Button {
                hideKeyboard()
                let candidate = SetEntry(weight: weight, reps: reps)
                let isRecord = store.isWeightRecord(candidate, exerciseId: exercise.id, excluding: nil)
                withAnimation(.snappy) {
                    store.quickLog(exerciseId: exercise.id, weight: weight, reps: reps)
                    recordFlash = isRecord
                }
                added += 1
            } label: {
                Label("Записати підхід", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .primaryButton()
            .disabled(reps <= 0)
            .sensoryFeedback(.success, trigger: added)
            if recordFlash {
                Label("Новий рекорд ваги!", systemImage: "trophy.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.yellow)
                    .symbolEffect(.bounce, value: added)
                    .transition(.scale.combined(with: .opacity))
            }
            if !today.isEmpty {
                Text("Сьогодні (утримуйте, щоб видалити):")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 6) {
                    ForEach(today) { set in
                        Text("\(Fmt.one(set.weight)) × \(set.reps)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.green.opacity(0.15), in: Capsule())
                            .contextMenu {
                                Button("Видалити", systemImage: "trash", role: .destructive) {
                                    withAnimation(.snappy) {
                                        store.deleteQuickSet(exerciseId: exercise.id, setId: set.id)
                                    }
                                }
                            }
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            Text("Підходи зберігаються в історії та на графіку прогресу. Крок ваги: \(Fmt.one(exercise.equipment.increment)) кг.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .onAppear {
            guard !prefilled else { return }
            prefilled = true
            if let last = store.lastPerformance(of: exercise.id, excluding: nil)?.sets.last {
                weight = last.weight
                reps = last.reps
            }
        }
    }
}

// MARK: - Заміна вправи схожою

struct AlternativesSheet: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) var dismiss
    let exercise: Exercise
    var onPick: (Exercise) -> Void
    @State var aiItems: [AIAlternative] = []
    @State var loading = false
    @State var errorText: String? = nil
    @State var note = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ExerciseThumb(exercise: exercise, width: 72, height: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Замінюємо").font(.caption).foregroundStyle(.secondary)
                            Text(exercise.name).font(.headline)
                        }
                    }
                }
                Section("Схожі з бібліотеки") {
                    ForEach(store.alternatives(for: exercise)) { alternative in
                        Button {
                            onPick(alternative)
                            dismiss()
                        } label: {
                            ExerciseRow(exercise: alternative)
                        }
                    }
                }
                Section {
                    TextField("Побажання: «болить плече», «немає тренажера»…", text: $note, axis: .vertical)
                    Button {
                        Task { await loadAI() }
                    } label: {
                        HStack(spacing: 8) {
                            if loading {
                                ProgressView()
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(loading ? "Підбираю…" : "Підібрати з ШІ")
                        }
                    }
                    .disabled(loading || !router.hasAIKey)
                    if let errorText {
                        Text(errorText).font(.footnote).foregroundStyle(.red)
                    }
                    ForEach(aiItems, id: \.self) { item in
                        Button {
                            let id = store.resolveExercise(named: item.name)
                            onPick(store.exercise(id))
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                ExerciseThumb(exercise: preview(item))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).foregroundStyle(.primary)
                                    Text(item.why).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                } header: {
                    Text("Порада ШІ")
                }
            }
            .appBackground()
            .animation(.snappy, value: aiItems)
            .navigationTitle("Заміна вправи")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
            }
        }
    }

    private func preview(_ item: AIAlternative) -> Exercise {
        let target = AppStore.normalize(item.name)
        return store.allExercises.first { AppStore.normalize($0.name) == target }
            ?? Exercise(id: "preview", name: item.name, muscle: exercise.muscle, equipment: Equipment.guess(from: item.name))
    }

    private func loadAI() async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            aiItems = try await Claude.suggestAlternatives(for: exercise, library: store.allExercises.map(\.name), note: note)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Графік прогресу по вправі

enum ChartMetric: String, CaseIterable, Identifiable {
    case e1rm, weight, volume
    var id: String { rawValue }

    var title: String {
        switch self {
        case .e1rm: return "1ПМ"
        case .weight: return "Вага"
        case .volume: return "Тоннаж"
        }
    }
}
