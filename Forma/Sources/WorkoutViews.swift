import Charts
import SwiftUI

struct SessionRef: Identifiable, Hashable {
    let id: UUID
}

// MARK: - Головний екран тренувань

struct WorkoutHomeView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @State var presented: SessionRef? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let active = store.activeSession {
                        activeCard(active)
                    }
                    programBlock
                    actionsRow
                    historyBlock
                    moreBlock
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
                .animation(.snappy, value: store.activeSession?.id)
            }
            .background(AppBackground())
            .navigationTitle("Тренування")
            .fullScreenCover(item: $presented) { ref in
                if let session = store.session(ref.id) {
                    WorkoutEditorView(session: session)
                        .environmentObject(store)
                        .environmentObject(router)
                }
            }
        }
    }

    private func start(_ day: ProgramDay?) {
        let session = store.startSession(day: day)
        presented = SessionRef(id: session.id)
    }

    private func activeCard(_ active: WorkoutSession) -> some View {
        Button {
            presented = SessionRef(id: active.id)
        } label: {
            HStack(spacing: 14) {
                IconBadge(systemImage: "figure.strengthtraining.traditional", color: .red, size: 46)
                    .symbolEffect(.pulse)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Тренування триває").font(.caption.weight(.semibold)).foregroundStyle(Color.red)
                    Text(active.title).font(.headline)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(Fmt.duration(context.date.timeIntervalSince(active.startedAt)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "play.fill").font(.title3).foregroundStyle(Color.red)
            }
            .padding(16)
            .glassCard(tint: .red)
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    @ViewBuilder
    private var programBlock: some View {
        if let program = store.activeProgram {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: program.name, systemImage: "list.bullet.rectangle.portrait")
                if !program.notes.isEmpty {
                    Text(program.notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                ForEach(program.days) { day in
                    ProgramDayCard(day: day, disabled: store.activeSession != nil) { start(day) }
                        .cardScrollEffect()
                }
            }
        } else {
            emptyProgramCard
        }
    }

    private var emptyProgramCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconBadge(systemImage: "dumbbell.fill", color: Theme.green, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ще немає програми").font(.headline)
                    Text("Виберіть шаблон, складіть свою або попросіть помічника.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            NavigationLink {
                ProgramTemplatesView()
            } label: {
                Label("Вибрати шаблон", systemImage: "square.grid.2x2").frame(maxWidth: .infinity)
            }
            .primaryButton()
            HStack {
                NavigationLink {
                    ProgramEditorView(program: WorkoutProgram(name: "Моя програма", days: [ProgramDay(name: "День 1", exercises: [])]), isNew: true)
                } label: {
                    Label("Своя", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
                }
                .secondaryButton()
                Button {
                    router.ask("Склади мені програму тренувань у залі під мою ціль і профіль. Спершу уточни, якщо чогось не вистачає: скільки днів на тиждень, досвід, травми, обладнання.")
                } label: {
                    Label("Помічник", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .secondaryButton()
            }
        }
        .padding(16)
        .glassCard()
    }

    private var actionsRow: some View {
        HStack(spacing: 10) {
            Button {
                start(nil)
            } label: {
                tile("Вільне тренування", "plus.circle.fill")
            }
            .buttonStyle(.plain)
            .disabled(store.activeSession != nil)
            Button {
                router.ask("Подивись на мою програму та останні тренування. Що варто змінити, щоб прогресувати? Якщо потрібні зміни — запропонуй оновлену програму.")
            } label: {
                tile("Порада помічника", "sparkles")
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Theme.green)
    }

    private func tile(_ title: String, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2)
            Text(title).font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .glassCard(cornerRadius: 20)
    }

    @ViewBuilder
    private var historyBlock: some View {
        let sessions = store.finishedSessions
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Історія", systemImage: "clock.arrow.circlepath")
                ForEach(Array(sessions.prefix(5))) { session in
                    NavigationLink {
                        SessionDetailView(sessionId: session.id)
                    } label: {
                        SessionRow(session: session)
                            .padding(14)
                            .glassCard(cornerRadius: 20)
                    }
                    .buttonStyle(.plain)
                    .cardScrollEffect()
                }
                if sessions.count > 5 {
                    NavigationLink {
                        HistoryListView()
                    } label: {
                        Text("Уся історія (\(sessions.count))").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    .secondaryButton()
                }
            }
        }
    }

    private var moreBlock: some View {
        VStack(spacing: 0) {
            moreRow("Мої програми", "list.bullet.rectangle", .blue) { ProgramsListView() }
            Divider().padding(.leading, 62)
            moreRow("Бібліотека вправ і тренажерів", "dumbbell.fill", .orange) { ExerciseLibraryView() }
            Divider().padding(.leading, 62)
            moreRow("Базові поради з тренувань", "lightbulb.fill", .yellow) { TipsView() }
        }
        .glassCard()
    }

    private func moreRow<Destination: View>(_ title: String, _ icon: String, _ color: Color,
                                            @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                IconBadge(systemImage: icon, color: color, size: 34)
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ProgramDayCard: View {
    @EnvironmentObject var store: AppStore
    let day: ProgramDay
    let disabled: Bool
    var onStart: () -> Void

    private var estimatedMinutes: Int {
        day.exercises.reduce(0) { $0 + $1.sets * (40 + $1.restSec) } / 60
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.name).font(.title3.weight(.bold))
                    Text("\(day.exercises.count) вправ · ~\(estimatedMinutes) хв")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onStart) {
                    Label("Почати", systemImage: "play.fill").font(.subheadline.weight(.semibold))
                }
                .primaryButton()
                .disabled(disabled)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(day.exercises) { planned in
                        let exercise = store.exercise(planned.exerciseId)
                        VStack(alignment: .leading, spacing: 4) {
                            ExerciseThumb(exercise: exercise, width: 100, height: 74)
                            Text(exercise.name)
                                .font(.caption2)
                                .lineLimit(2)
                                .frame(width: 100, alignment: .leading)
                            Text("\(planned.sets)×\(planned.repsText)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .glassCard()
    }
}

struct SessionRow: View {
    @EnvironmentObject var store: AppStore
    let session: WorkoutSession

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemImage: "checkmark", color: Theme.green, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(session.title).font(.headline)
                    Spacer()
                    Text(DayKey.pretty(session.day)).font(.caption).foregroundStyle(.secondary)
                }
                Text(session.exercises.map { store.exerciseName($0.exerciseId) }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 12) {
                    if let duration = session.duration {
                        Label(Fmt.duration(duration), systemImage: "clock")
                    }
                    Label("\(Fmt.int(session.volume)) кг", systemImage: "scalemass")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Тренування (активне або редагування минулого)

struct WorkoutEditorView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) var dismiss
    @State var session: WorkoutSession
    @State var showPicker = false
    @State var showFinish = false
    @State var restEnd: Date? = nil
    @State var restTotal = 90
    @State var infoExercise: Exercise? = nil
    @State var replacing: SessionRef? = nil
    let isActive: Bool

    init(session: WorkoutSession) {
        _session = State(initialValue: session)
        isActive = session.finishedAt == nil
    }

    var body: some View {
        NavigationStack {
            List {
                if isActive {
                    Section {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Label("Триває \(Fmt.duration(context.date.timeIntervalSince(session.startedAt)))", systemImage: "stopwatch")
                                .foregroundStyle(.secondary)
                        }
                        TextField("Назва тренування", text: $session.title)
                    }
                } else {
                    Section {
                        TextField("Назва тренування", text: $session.title)
                        DatePicker("Дата", selection: $session.startedAt, displayedComponents: .date)
                    }
                }
                ForEach($session.exercises) { $exercise in
                    ExerciseSessionSection(
                        exercise: $exercise,
                        info: store.exercise(exercise.exerciseId),
                        hint: store.progressionAdvice(exerciseId: exercise.exerciseId, repsMin: exercise.repsMin,
                                                      repsMax: exercise.repsMax, excluding: session.id),
                        onSetDone: { rest in
                            if isActive {
                                withAnimation(.snappy) {
                                    restTotal = rest
                                    restEnd = Date().addingTimeInterval(TimeInterval(rest))
                                }
                            }
                        },
                        onInfo: { infoExercise = store.exercise(exercise.exerciseId) },
                        onRemove: {
                            hideKeyboard()
                            let id = exercise.id
                            session.exercises.removeAll { $0.id == id }
                        },
                        onReplace: { replacing = SessionRef(id: exercise.id) },
                        isRecord: { set in
                            store.isWeightRecord(set, exerciseId: exercise.exerciseId, excluding: session.id)
                        }
                    )
                }
                Section {
                    Button {
                        showPicker = true
                    } label: {
                        Label("Додати вправу", systemImage: "plus")
                    }
                }
                if !isActive {
                    Section {
                        Button("Видалити тренування", role: .destructive) {
                            store.deleteSession(id: session.id)
                            dismiss()
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                if let end = restEnd {
                    RestBanner(end: end, total: restTotal) {
                        withAnimation(.snappy) { restEnd = nil }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .appBackground()
            .navigationTitle(isActive ? "Тренування" : "Редагування")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isActive ? "Згорнути" : "Скасувати") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isActive {
                        Button("Завершити") { showFinish = true }.bold()
                    } else {
                        Button("Зберегти") {
                            session.day = DayKey.key(session.startedAt)
                            store.updateSession(session)
                            dismiss()
                        }
                        .bold()
                    }
                }
            }
            .keyboardDoneButton()
            .onChange(of: session) { _, newValue in
                if isActive { store.updateSession(newValue) }
            }
            .confirmationDialog("Завершити тренування?", isPresented: $showFinish, titleVisibility: .visible) {
                Button("Зберегти лише відмічені ✓") { finish(onlyDone: true) }
                Button("Зарахувати всі заповнені підходи") { finish(onlyDone: false) }
                Button("Видалити це тренування", role: .destructive) {
                    store.cancelSession(id: session.id)
                    dismiss()
                }
                Button("Продовжити тренування", role: .cancel) {}
            }
            .sheet(isPresented: $showPicker) {
                ExercisePickerView { picked in
                    session.exercises.append(store.makeSessionExercise(exerciseId: picked.id, sets: 3, repsMin: 8, repsMax: 12, restSec: 90))
                }
                .environmentObject(store)
            }
            .sheet(item: $infoExercise) { exercise in
                ExerciseInfoSheet(exercise: exercise)
                    .environmentObject(store)
                    .environmentObject(router)
            }
            .sheet(item: $replacing) { ref in
                if let current = session.exercises.first(where: { $0.id == ref.id }) {
                    AlternativesSheet(exercise: store.exercise(current.exerciseId)) { picked in
                        replaceExercise(ref.id, with: picked)
                    }
                    .environmentObject(store)
                    .environmentObject(router)
                }
            }
        }
    }

    private func replaceExercise(_ id: UUID, with picked: Exercise) {
        guard let index = session.exercises.firstIndex(where: { $0.id == id }) else { return }
        let old = session.exercises[index]
        var rebuilt = store.makeSessionExercise(exerciseId: picked.id, sets: max(old.sets.count, 1), repsMin: old.repsMin,
                                                repsMax: old.repsMax, restSec: old.restSec, note: old.note)
        rebuilt.id = old.id
        withAnimation(.snappy) { session.exercises[index] = rebuilt }
    }

    private func finish(onlyDone: Bool) {
        hideKeyboard()
        store.finishSession(session, onlyDone: onlyDone)
        dismiss()
    }
}

struct ExerciseSessionSection: View {
    @Binding var exercise: SessionExercise
    let info: Exercise
    let hint: String?
    var onSetDone: (Int) -> Void
    var onInfo: () -> Void
    var onRemove: () -> Void
    var onReplace: () -> Void = {}
    var isRecord: (SetEntry) -> Bool = { _ in false }

    private var planText: String {
        let reps = exercise.repsMin == exercise.repsMax ? "\(exercise.repsMin)" : "\(exercise.repsMin)–\(exercise.repsMax)"
        return "План: \(exercise.sets.count) × \(reps) повт., відпочинок \(exercise.restSec) с"
    }

    var body: some View {
        Section {
            if exercise.repsMax > 0 {
                Text(planText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !exercise.note.isEmpty {
                Text(exercise.note).font(.caption).foregroundStyle(.secondary)
            }
            if let hint {
                Label(hint, systemImage: "arrow.up.right.circle")
                    .font(.caption)
                    .foregroundStyle(.blue)
            }
            HStack {
                Text("#").frame(width: 28, alignment: .leading)
                Text("Вага, кг").frame(maxWidth: .infinity)
                Text("Повтори").frame(maxWidth: .infinity)
                Text("✓").frame(width: 40)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            ForEach($exercise.sets) { $set in
                SetRow(number: (exercise.sets.firstIndex(where: { $0.id == set.id }) ?? 0) + 1, set: $set,
                       isRecord: isRecord(set)) {
                    onSetDone(exercise.restSec)
                }
            }
            HStack {
                Button {
                    let last = exercise.sets.last
                    exercise.sets.append(SetEntry(weight: last?.weight ?? 0, reps: last?.reps ?? max(exercise.repsMin, 1)))
                } label: {
                    Label("Підхід", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                Spacer()
                if exercise.sets.count > 1 {
                    Button(role: .destructive) {
                        hideKeyboard()
                        exercise.sets.removeLast()
                    } label: {
                        Label("Прибрати", systemImage: "minus")
                    }
                    .buttonStyle(.borderless)
                }
            }
            .font(.subheadline)
        } header: {
            HStack(spacing: 10) {
                Button(action: onInfo) {
                    ExerciseThumb(exercise: info, width: 48, height: 36)
                }
                .buttonStyle(.plain)
                Text(info.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Menu {
                    Button("Техніка виконання", systemImage: "info.circle", action: onInfo)
                    Button("Замінити схожою", systemImage: "arrow.triangle.2.circlepath", action: onReplace)
                    Button("Видалити вправу", systemImage: "trash", role: .destructive, action: onRemove)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
            }
            .textCase(nil)
        }
    }
}

struct SetRow: View {
    let number: Int
    @Binding var set: SetEntry
    var isRecord = false
    var onDone: () -> Void

    var body: some View {
        HStack {
            Group {
                if isRecord {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(Color.yellow)
                        .symbolEffect(.bounce, value: isRecord)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("\(number)").foregroundStyle(.secondary)
                }
            }
            .frame(width: 28, alignment: .leading)
            .animation(.snappy, value: isRecord)
            DecimalField(placeholder: "0", value: $set.weight)
                .multilineTextAlignment(.center)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: .infinity)
            IntField(placeholder: "0", value: $set.reps)
                .multilineTextAlignment(.center)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: .infinity)
            Button {
                withAnimation(.snappy) { set.done.toggle() }
                if set.done { onDone() }
            } label: {
                Image(systemName: set.done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.done ? Color.green : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: set.done)
            }
            .buttonStyle(.borderless)
            .frame(width: 40)
            .sensoryFeedback(.impact(weight: .light), trigger: set.done)
        }
        .listRowBackground(set.done ? Color.green.opacity(0.12) : nil)
    }
}

struct RestBanner: View {
    let end: Date
    let total: Int
    var onClose: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(end.timeIntervalSince(context.date).rounded(.up)))
            let fraction = total > 0 ? Double(remaining) / Double(total) : 0
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.1), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(remaining > 0 ? Theme.green : Color.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: remaining)
                    Image(systemName: remaining > 0 ? "timer" : "bell.fill")
                        .font(.caption.weight(.bold))
                        .symbolEffect(.bounce, value: remaining == 0)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(remaining > 0 ? "Відпочинок" : "Час наступного підходу!")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(remaining > 0 ? "\(remaining / 60):\(String(format: "%02d", remaining % 60))" : "Поїхали!")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: remaining)
                }
                Spacer()
                Button(remaining > 0 ? "Пропустити" : "OK", action: onClose)
                    .secondaryButton()
            }
            .padding(12)
            .glassCard(cornerRadius: 24, tint: remaining > 0 ? nil : Theme.green)
            .padding(.horizontal)
            .padding(.top, 4)
            .sensoryFeedback(.warning, trigger: remaining == 0) { _, isZero in isZero }
        }
    }
}

// MARK: - Вибір і створення вправ

struct ExercisePickerView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    var onPick: (Exercise) -> Void
    @State var query = ""
    @State var showNew = false
    @State var created: Exercise? = nil

    var body: some View {
        NavigationStack {
            ExerciseListContent(query: query) { exercise in
                Button {
                    onPick(exercise)
                    dismiss()
                } label: {
                    ExerciseRow(exercise: exercise)
                }
            } header: {
                Section {
                    Button {
                        showNew = true
                    } label: {
                        Label("Створити свою вправу", systemImage: "plus")
                    }
                }
            }
            .searchable(text: $query, prompt: "Пошук вправи")
            .appBackground()
            .navigationTitle("Вибір вправи")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
            }
            .sheet(isPresented: $showNew, onDismiss: {
                if let created {
                    onPick(created)
                    dismiss()
                }
            }) {
                NewExerciseView { exercise in created = exercise }
                    .environmentObject(store)
            }
        }
    }
}

/// Список вправ, згрупований за м'язами, з пошуком.
struct ExerciseListContent<Row: View, Header: View>: View {
    @EnvironmentObject var store: AppStore
    let query: String
    @ViewBuilder var row: (Exercise) -> Row
    @ViewBuilder var header: () -> Header

    private var filtered: [Exercise] {
        let q = query.lowercased().trimmed
        guard !q.isEmpty else { return store.allExercises }
        return store.allExercises.filter { $0.name.lowercased().contains(q) || $0.equipment.title.lowercased().contains(q) }
    }

    var body: some View {
        List {
            header()
            ForEach(MuscleGroup.allCases) { group in
                let items = filtered.filter { $0.muscle == group }
                if !items.isEmpty {
                    Section(group.title) {
                        ForEach(items) { exercise in
                            row(exercise)
                        }
                    }
                }
            }
        }
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        HStack(spacing: 12) {
            ExerciseThumb(exercise: exercise)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).foregroundStyle(.primary)
                Text(exercise.equipment.title + (exercise.isCustom ? " · своя" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct NewExerciseView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    var onSaved: (Exercise) -> Void
    @State var name = ""
    @State var muscle: MuscleGroup = .chest
    @State var equipment: Equipment = .machine
    @State var tip = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Назва (напр. «Жим у тренажері Хаммер»)", text: $name)
                    Picker("М'язи", selection: $muscle) {
                        ForEach(MuscleGroup.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Обладнання", selection: $equipment) {
                        ForEach(Equipment.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Нотатка (налаштування тренажера, техніка)") {
                    TextField("Напр.: сидіння на 4, спинка на 2", text: $tip, axis: .vertical)
                }
            }
            .appBackground()
            .navigationTitle("Нова вправа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Скасувати") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") {
                        let exercise = store.addCustomExercise(name: name, muscle: muscle, equipment: equipment, tip: tip)
                        onSaved(exercise)
                        dismiss()
                    }
                    .disabled(name.trimmed.isEmpty)
                }
            }
        }
    }
}

// MARK: - Бібліотека вправ і прогрес по вправі

struct ExerciseLibraryView: View {
    @EnvironmentObject var store: AppStore
    @State var query = ""
    @State var showNew = false

    var body: some View {
        ExerciseListContent(query: query) { exercise in
            NavigationLink {
                ExerciseDetailView(exercise: exercise)
            } label: {
                ExerciseRow(exercise: exercise)
            }
        } header: {
            Section {
                Button {
                    showNew = true
                } label: {
                    Label("Додати свою вправу або тренажер", systemImage: "plus")
                }
            }
        }
        .searchable(text: $query, prompt: "Пошук вправи")
        .appBackground()
        .navigationTitle("Вправи")
        .sheet(isPresented: $showNew) {
            NewExerciseView { _ in }
                .environmentObject(store)
        }
    }
}

struct ExerciseDetailView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) var dismiss
    let exercise: Exercise
    @State var aiText: String? = nil
    @State var loading = false
    @State var errorText: String? = nil
    @State var metric: ChartMetric = .e1rm

    var body: some View {
        let history = store.history(of: exercise.id)
        let guide = ExerciseGuides.guide(for: exercise.id)
        let records = store.records(of: exercise.id)
        List {
            Section {
                ExerciseDemo(exercise: exercise)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                if ExerciseArt.hasArt(exercise.id) {
                    Text("Торкніться фото, щоб зупинити або продовжити анімацію. Фото: Free Exercise DB (суспільне надбання).")
                }
            }
            Section {
                FlowLayout(spacing: 8) {
                    pill(exercise.equipment.title, "dumbbell.fill", .orange)
                    pill(exercise.muscle.title, exercise.muscle.symbol, exercise.muscle.color)
                    if let guide {
                        pill(guide.levelTitle, "chart.bar.fill", .blue)
                        pill(guide.compound ? "Багатосуглобова" : "Ізолююча", "point.3.connected.trianglepath.dotted", .purple)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
            Section("Які м'язи працюють") {
                if let guide {
                    MuscleChips(title: "Основні", muscles: guide.primary, strong: true)
                    if !guide.secondary.isEmpty {
                        MuscleChips(title: "Допоміжні", muscles: guide.secondary, strong: false)
                    }
                } else {
                    LabeledContent("Група м'язів", value: exercise.muscle.title)
                }
            }
            Section("Записати результат") {
                ExerciseQuickLog(exercise: exercise)
            }
            if records.sessions > 0 {
                Section("Особисті рекорди") {
                    RecordsGrid(records: records)
                }
            }
            if !history.isEmpty {
                Section("Прогрес") {
                    Picker("Показник", selection: $metric) {
                        ForEach(ChartMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    ExerciseProgressChart(points: history, metric: metric)
                        .frame(height: 190)
                        .padding(.vertical, 6)
                }
            }
            if let guide {
                Section("Техніка покроково") {
                    ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Theme.green, in: Circle())
                            Text(step).font(.subheadline)
                        }
                    }
                }
                Section("Типові помилки") {
                    ForEach(guide.mistakes, id: \.self) { mistake in
                        Label {
                            Text(mistake).font(.subheadline)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                        }
                    }
                }
            }
            if !exercise.tip.isEmpty {
                Section(exercise.isCustom ? "Нотатка" : "Головне") {
                    Text(exercise.tip)
                }
            }
            Section("Детальне пояснення (ШІ)") {
                if let aiText {
                    Text(markdown(aiText)).textSelection(.enabled)
                } else if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Готую пояснення…").foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        Task { await explain() }
                    } label: {
                        Label("Пояснити техніку й типові помилки", systemImage: "sparkles")
                    }
                }
                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(.red)
                }
            }
            Section("Схожі вправи") {
                ForEach(store.alternatives(for: exercise, limit: 5)) { alternative in
                    NavigationLink {
                        ExerciseDetailView(exercise: alternative)
                    } label: {
                        ExerciseRow(exercise: alternative)
                    }
                }
                Button {
                    router.ask("Підбери кілька замін для вправи «\(exercise.name)» на ті самі м'язи з урахуванням мого обладнання. Якщо вона є в моїй програмі — запропонуй заміну карткою.")
                } label: {
                    Label("Спитати помічника про заміну", systemImage: "sparkles")
                }
            }
            if !history.isEmpty {
                Section("Історія") {
                    ForEach(history.reversed()) { point in
                        HStack {
                            Text(DayKey.short(date: point.date))
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(point.bestSet).monospacedDigit()
                                if point.e1rm > 0 {
                                    Text("1ПМ ≈ \(Fmt.one(point.e1rm)) кг · тоннаж \(Fmt.int(point.volume)) кг")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if exercise.isCustom {
                Section {
                    Button("Видалити вправу", role: .destructive) {
                        store.deleteCustomExercise(id: exercise.id)
                        dismiss()
                    }
                }
            }
        }
        .appBackground()
        .keyboardDoneButton()
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func pill(_ title: String, _ icon: String, _ color: Color) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .foregroundStyle(color)
            .glassCard(cornerRadius: 14, tint: color)
    }

    private func explain() async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            aiText = try await Claude.ask("Поясни техніку вправи «\(exercise.name)» (\(exercise.equipment.title.lowercased())): вихідне положення, виконання, дихання, типові помилки, як підібрати робочу вагу і на що зважати для безпеки. Коротко, по пунктах.")
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct ExerciseInfoSheet: View {
    @Environment(\.dismiss) var dismiss
    let exercise: Exercise

    var body: some View {
        NavigationStack {
            ExerciseDetailView(exercise: exercise)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { dismiss() }
                    }
                }
        }
    }
}

struct ExerciseProgressChart: View {
    let points: [ExercisePoint]
    var metric: ChartMetric = .e1rm

    private var useReps: Bool { points.allSatisfy { $0.topWeight == 0 } }

    private func value(_ point: ExercisePoint) -> Double {
        if useReps { return Double(point.maxReps) }
        switch metric {
        case .e1rm: return point.e1rm
        case .weight: return point.topWeight
        case .volume: return point.volume
        }
    }

    private var caption: String {
        if useReps { return "Максимум повторів" }
        switch metric {
        case .e1rm: return "Розрахунковий 1ПМ, кг"
        case .weight: return "Найбільша вага, кг"
        case .volume: return "Тоннаж за тренування, кг"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Chart(points) { point in
                LineMark(x: .value("Дата", point.date), y: .value("Значення", value(point)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Theme.green)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value("Дата", point.date), y: .value("Значення", value(point)))
                    .foregroundStyle(Theme.green)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .animation(.snappy, value: metric)
        }
    }
}

// MARK: - Програми

struct ProgramsListView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        List {
            Section {
                ForEach(store.data.programs) { program in
                    NavigationLink {
                        ProgramEditorView(program: program, isNew: false)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(program.name)
                                Text("\(program.days.count) дн. · \(program.exerciseCount) вправ")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if program.id == store.activeProgram?.id {
                                Text("Активна").font(.caption.bold()).foregroundStyle(.green)
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button("Активна") { store.setActiveProgram(program.id) }
                            .tint(.green)
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { store.data.programs[$0].id }
                    ids.forEach { store.deleteProgram(id: $0) }
                }
            } footer: {
                if !store.data.programs.isEmpty {
                    Text("Свайп праворуч — зробити активною, ліворуч — видалити.")
                }
            }
            Section {
                NavigationLink {
                    ProgramEditorView(program: WorkoutProgram(name: "Нова програма", days: [ProgramDay(name: "День 1", exercises: [])]), isNew: true)
                } label: {
                    Label("Нова програма", systemImage: "plus")
                }
                NavigationLink {
                    ProgramTemplatesView()
                } label: {
                    Label("Шаблони програм", systemImage: "square.grid.2x2")
                }
            }
        }
        .appBackground()
        .navigationTitle("Програми")
    }
}

struct ProgramTemplatesView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        List {
            ForEach(ExerciseLibrary.templates) { template in
                Section {
                    Text(template.notes).font(.footnote).foregroundStyle(.secondary)
                    ForEach(template.days) { day in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(day.name).font(.subheadline.bold())
                            Text(day.exercises.map { "\(store.exerciseName($0.exerciseId)) \($0.sets)×\($0.repsText)" }.joined(separator: "\n"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        let copy = template.cloned()
                        store.saveProgram(copy)
                        store.setActiveProgram(copy.id)
                        dismiss()
                    } label: {
                        Label("Додати й зробити активною", systemImage: "checkmark.circle")
                    }
                } header: {
                    Text(template.name).font(.headline).textCase(nil)
                }
            }
        }
        .appBackground()
        .navigationTitle("Шаблони")
    }
}

struct ProgramSlot: Identifiable {
    let dayId: UUID
    let plannedId: UUID
    let exerciseId: String
    var id: UUID { plannedId }
}

struct ProgramEditorView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) var dismiss
    @State var program: WorkoutProgram
    let isNew: Bool
    @State var pickerFor: SessionRef? = nil
    @State var replacing: ProgramSlot? = nil

    init(program: WorkoutProgram, isNew: Bool) {
        _program = State(initialValue: program)
        self.isNew = isNew
    }

    var body: some View {
        List {
            Section("Програма") {
                TextField("Назва програми", text: $program.name)
                TextField("Нотатки (як чергувати дні, прогресія)", text: $program.notes, axis: .vertical)
            }
            ForEach($program.days) { $day in
                Section {
                    TextField("Назва дня", text: $day.name)
                        .font(.headline)
                    ForEach($day.exercises) { $planned in
                        NavigationLink {
                            PlannedExerciseEditor(planned: $planned, name: store.exerciseName(planned.exerciseId))
                        } label: {
                            HStack(spacing: 10) {
                                ExerciseThumb(exercise: store.exercise(planned.exerciseId), width: 48, height: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.exerciseName(planned.exerciseId))
                                    Text("\(planned.sets) × \(planned.repsText) · відпочинок \(planned.restSec) с")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                replacing = ProgramSlot(dayId: day.id, plannedId: planned.id, exerciseId: planned.exerciseId)
                            } label: {
                                Label("Замінити", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .tint(.orange)
                        }
                        .contextMenu {
                            Button("Замінити схожою", systemImage: "arrow.triangle.2.circlepath") {
                                replacing = ProgramSlot(dayId: day.id, plannedId: planned.id, exerciseId: planned.exerciseId)
                            }
                        }
                    }
                    .onDelete { offsets in
                        $day.wrappedValue.exercises.remove(atOffsets: offsets)
                    }
                    .onMove { source, destination in
                        $day.wrappedValue.exercises.move(fromOffsets: source, toOffset: destination)
                    }
                    Button {
                        pickerFor = SessionRef(id: day.id)
                    } label: {
                        Label("Додати вправу", systemImage: "plus")
                    }
                    Button(role: .destructive) {
                        let id = day.id
                        program.days.removeAll { $0.id == id }
                    } label: {
                        Label("Видалити день", systemImage: "trash")
                    }
                }
            }
            Section {
                Button {
                    program.days.append(ProgramDay(name: "День \(program.days.count + 1)", exercises: []))
                } label: {
                    Label("Додати тренувальний день", systemImage: "calendar.badge.plus")
                }
            } footer: {
                Text("Свайп праворуч по вправі — замінити схожою, ліворуч — видалити.")
            }
            Section {
                Button {
                    store.saveProgram(program)
                    router.ask("Покращ мою програму «\(program.name)»: подивись на останні тренування й прогрес, мою мету й рівень. Поясни, що й чому змінити, і запропонуй оновлену програму карткою.")
                } label: {
                    Label("Покращити програму з ШІ", systemImage: "sparkles")
                }
            }
            if !isNew {
                Section {
                    Button("Зробити активною") { store.setActiveProgram(program.id) }
                    Button("Видалити програму", role: .destructive) {
                        store.deleteProgram(id: program.id)
                        dismiss()
                    }
                }
            }
        }
        .appBackground()
        .navigationTitle(isNew ? "Нова програма" : "Редагування")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                EditButton()
                Button("Зберегти") {
                    store.saveProgram(program)
                    dismiss()
                }
                .bold()
                .disabled(program.name.trimmed.isEmpty)
            }
        }
        .sheet(item: $replacing) { slot in
            AlternativesSheet(exercise: store.exercise(slot.exerciseId)) { picked in
                if let d = program.days.firstIndex(where: { $0.id == slot.dayId }),
                   let e = program.days[d].exercises.firstIndex(where: { $0.id == slot.plannedId }) {
                    withAnimation(.snappy) { program.days[d].exercises[e].exerciseId = picked.id }
                }
            }
            .environmentObject(store)
            .environmentObject(router)
        }
        .sheet(item: $pickerFor) { ref in
            ExercisePickerView { picked in
                if let index = program.days.firstIndex(where: { $0.id == ref.id }) {
                    program.days[index].exercises.append(
                        PlannedExercise(exerciseId: picked.id, sets: 3, repsMin: 8, repsMax: 12, restSec: 90)
                    )
                }
            }
            .environmentObject(store)
        }
    }
}

struct PlannedExerciseEditor: View {
    @Binding var planned: PlannedExercise
    let name: String

    var body: some View {
        Form {
            Section {
                Text(name).font(.headline)
            }
            Section("План") {
                Stepper("Підходів: \(planned.sets)", value: $planned.sets, in: 1...10)
                Stepper("Повторів від: \(planned.repsMin)", value: $planned.repsMin, in: 1...100)
                Stepper("Повторів до: \(planned.repsMax)", value: $planned.repsMax, in: 1...100)
                Stepper("Відпочинок: \(planned.restSec) с", value: $planned.restSec, in: 15...600, step: 15)
            }
            Section("Нотатка") {
                TextField("Напр.: темп 3-1-1, сидіння на 4", text: $planned.note, axis: .vertical)
            }
        }
        .appBackground()
        .navigationTitle("Вправа в програмі")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: planned.repsMin) { _, newValue in
            if planned.repsMax < newValue { planned.repsMax = newValue }
        }
        .onChange(of: planned.repsMax) { _, newValue in
            if planned.repsMin > newValue { planned.repsMin = newValue }
        }
    }
}

// MARK: - Історія

struct SessionDetailView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    let sessionId: UUID
    @State var editing: SessionRef? = nil

    var body: some View {
        Group {
            if let session = store.session(sessionId) {
                List {
                    Section {
                        LabeledContent("Дата", value: DayKey.pretty(session.day))
                        if let duration = session.duration {
                            LabeledContent("Тривалість", value: Fmt.duration(duration))
                        }
                        LabeledContent("Тоннаж", value: "\(Fmt.int(session.volume)) кг")
                    }
                    ForEach(session.exercises) { exercise in
                        Section(store.exerciseName(exercise.exerciseId)) {
                            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                                HStack {
                                    Text("\(index + 1)").foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Fmt.one(set.weight)) кг × \(set.reps)").monospacedDigit()
                                }
                            }
                        }
                    }
                    Section {
                        Button {
                            router.ask("Проаналізуй моє тренування «\(session.title)» від \(session.day). Що вийшло добре, що покращити наступного разу?")
                        } label: {
                            Label("Обговорити з помічником", systemImage: "sparkles")
                        }
                    }
                }
                .appBackground()
                .navigationTitle(session.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Змінити") { editing = SessionRef(id: session.id) }
                }
            } else {
                ContentUnavailableView("Тренування видалено", systemImage: "trash")
            }
        }
        .sheet(item: $editing) { ref in
            if let session = store.session(ref.id) {
                WorkoutEditorView(session: session)
                    .environmentObject(store)
                    .environmentObject(router)
            }
        }
    }
}

struct HistoryListView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        List {
            ForEach(store.finishedSessions) { session in
                NavigationLink {
                    SessionDetailView(sessionId: session.id)
                } label: {
                    SessionRow(session: session)
                }
            }
            .onDelete { offsets in
                let ids = offsets.map { store.finishedSessions[$0].id }
                ids.forEach { store.deleteSession(id: $0) }
            }
        }
        .appBackground()
        .navigationTitle("Історія")
    }
}

// MARK: - Поради

struct TipsView: View {
    struct Tip: Identifiable {
        let icon: String
        let title: String
        let text: String
        var id: String { title }
    }

    let tips: [Tip] = [
        Tip(icon: "arrow.up.right", title: "Прогресивне навантаження",
            text: "М'язи ростуть, коли навантаження поступово зростає. Тримай діапазон повторів (напр. 8–12): коли в усіх підходах виходить верхня межа з правильною технікою — додай 2,5–5 кг і почни знову з нижньої межі. Застосунок підказує це під кожною вправою."),
        Tip(icon: "flame", title: "Розминка",
            text: "5–10 хв легкого кардіо, потім 1–3 розминкові підходи першої вправи з 40–70% робочої ваги. Так зменшується ризик травм і зростає сила в робочих підходах."),
        Tip(icon: "figure.strengthtraining.traditional", title: "Техніка важливіша за вагу",
            text: "Повна контрольована амплітуда, без ривків. Якщо техніка «пливе» — вага завелика. Опускання (негативна фаза) 2–3 секунди."),
        Tip(icon: "gauge.medium", title: "Наскільки важко має бути",
            text: "Робочі підходи закінчуй, коли в запасі лишається 1–3 повтори (RIR 1–3). Тренуватися до відмови в кожному підході не обов'язково."),
        Tip(icon: "calendar", title: "Частота й обсяг",
            text: "Кожну групу м'язів тренуй 2 рази на тиждень, приблизно 10–20 робочих підходів на групу за тиждень. Новачкам вистачить меншого."),
        Tip(icon: "fork.knife", title: "Харчування",
            text: "Білок 1,6–2,2 г на кг ваги щодня. Для схуднення — помірний дефіцит 10–20% (≈0,5–1% ваги на тиждень), для набору — профіцит 5–10%."),
        Tip(icon: "bed.double", title: "Відновлення",
            text: "Сон 7–9 годин — головний «спортпіт». Між тренуваннями однієї групи м'язів — 48–72 години."),
        Tip(icon: "cross.case", title: "Безпека",
            text: "Гострий біль у суглобах чи спині — привід зупинитися. При травмах і хронічних захворюваннях порадься з лікарем або фізичним терапевтом.")
    ]

    var body: some View {
        List {
            ForEach(tips) { tip in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(tip.title, systemImage: tip.icon).font(.headline)
                        Text(tip.text).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .appBackground()
        .navigationTitle("Поради")
    }
}
