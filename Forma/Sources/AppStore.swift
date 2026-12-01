import Foundation
import SwiftUI

enum AppTab: Hashable {
    case diary, workouts, progress, chat, profile
}

/// Перемикання вкладок і передача запитання в чат з інших екранів.
@MainActor
final class AppRouter: ObservableObject {
    @Published var tab: AppTab = .diary
    @Published var pendingPrompt: String?
    @Published var hasAIKey: Bool

    init() {
        hasAIKey = Claude.hasKey
    }

    func ask(_ prompt: String) {
        pendingPrompt = prompt
        tab = .chat
    }

    func refreshKey() {
        hasAIKey = Claude.hasKey
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var data: AppData {
        didSet { scheduleSave() }
    }

    private let fileURL: URL
    private let metaURL: URL
    private var saveTask: Task<Void, Never>?
    /// Мітки змін для синхронізації між пристроями.
    private(set) var meta: SyncMeta
    /// Дані на момент останнього проставлення міток.
    private var lastStamped: AppData
    /// Викликається, коли користувач щось змінив (для синхронізації).
    var onLocalChange: (() -> Void)?

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("forma-data.json")
        let metaFile = dir.appendingPathComponent("forma-sync-meta.json")
        fileURL = url
        metaURL = metaFile
        let loaded = AppStore.load(from: url)
        data = loaded
        lastStamped = loaded
        if let raw = try? Data(contentsOf: metaFile),
           let savedMeta = try? AppStore.makeDecoder().decode(SyncMeta.self, from: raw) {
            meta = savedMeta
        } else {
            meta = SyncMeta()
        }
    }

    // MARK: - Збереження

    private static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func load(from url: URL) -> AppData {
        guard let raw = try? Data(contentsOf: url) else { return AppData() }
        do {
            return try makeDecoder().decode(AppData.self, from: raw)
        } catch {
            // Не перезаписуємо пошкоджений файл мовчки — зберігаємо копію поруч.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingLastPathComponent().appendingPathComponent("forma-data-broken-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            return AppData()
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        let changed = stampChanges()
        do {
            let raw = try AppStore.makeEncoder().encode(data)
            try raw.write(to: fileURL, options: .atomic)
            let metaRaw = try AppStore.makeEncoder().encode(meta)
            try metaRaw.write(to: metaURL, options: .atomic)
        } catch {
            print("Forma: не вдалося зберегти дані: \(error)")
        }
        if changed { onLocalChange?() }
    }

    // MARK: - Синхронізація

    /// Проставляє мітки часу для змінених і видалених записів. Повертає true, якщо щось змінилось.
    @discardableResult
    private func stampChanges() -> Bool {
        guard lastStamped != data else { return false }
        let now = Date()
        let old = lastStamped
        var m = meta
        SyncEngine.stamp(old.diary, data.diary, kind: "diary", now: now, meta: &m)
        SyncEngine.stamp(old.customFoods, data.customFoods, kind: "food", now: now, meta: &m)
        SyncEngine.stamp(old.weights, data.weights, kind: "weight", now: now, meta: &m)
        SyncEngine.stamp(old.customExercises, data.customExercises, kind: "exercise", now: now, meta: &m)
        SyncEngine.stamp(old.programs, data.programs, kind: "program", now: now, meta: &m)
        SyncEngine.stamp(old.sessions, data.sessions, kind: "session", now: now, meta: &m)
        if old.profile != data.profile { m.stamps["profile"] = now }
        if old.activeProgramId != data.activeProgramId { m.stamps["activeProgram"] = now }
        if old.activeSessionId != data.activeSessionId { m.stamps["activeSession"] = now }
        meta = m
        lastStamped = data
        return true
    }

    func syncPayload() -> SyncPayload {
        SyncPayload(data: data, stamps: meta.stamps, tombstones: meta.tombstones)
    }

    /// Застосовує злиті дані з сервера, не позначаючи їх як нові локальні зміни.
    func applySynced(_ payload: SyncPayload) {
        meta = SyncMeta(stamps: payload.stamps, tombstones: payload.tombstones)
        lastStamped = payload.data
        if data != payload.data {
            data = payload.data
        }
        if let metaRaw = try? AppStore.makeEncoder().encode(meta) {
            try? metaRaw.write(to: metaURL, options: .atomic)
        }
    }

    func makeBackupFile() -> URL? {
        saveNow()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("forma-backup-\(DayKey.today).json")
        do {
            let raw = try AppStore.makeEncoder().encode(data)
            try raw.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    func importBackup(_ raw: Data) throws {
        guard let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              object["profile"] != nil || object["diary"] != nil else {
            throw AIError("Це не схоже на резервну копію Forma.")
        }
        data = try AppStore.makeDecoder().decode(AppData.self, from: raw)
        saveNow()
    }

    func resetAll() {
        data = AppData()
        saveNow()
    }

    // MARK: - Щоденник харчування

    func entries(day: String) -> [DiaryEntry] {
        data.diary.filter { $0.day == day }
    }

    func entries(day: String, meal: Meal) -> [DiaryEntry] {
        data.diary
            .filter { $0.day == day && $0.meal == meal }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func totals(day: String) -> Nutrients {
        entries(day: day).reduce(Nutrients.zero) { $0 + $1.total }
    }

    func totals(day: String, meal: Meal) -> Nutrients {
        entries(day: day, meal: meal).reduce(Nutrients.zero) { $0 + $1.total }
    }

    func addEntry(_ entry: DiaryEntry) {
        data.diary.append(entry)
    }

    func addFood(_ food: FoodItem, grams: Double, meal: Meal, day: String, rating: FoodRating? = nil) {
        addEntry(DiaryEntry(day: day, meal: meal, name: food.displayName, grams: grams, per100: food.per100, rating: rating))
    }

    func updateEntry(_ entry: DiaryEntry) {
        guard let index = data.diary.firstIndex(where: { $0.id == entry.id }) else { return }
        data.diary[index] = entry
    }

    func deleteEntry(id: UUID) {
        data.diary.removeAll { $0.id == id }
    }

    func saveCustomFood(_ food: FoodItem) {
        var item = food
        item.source = .custom
        if let index = data.customFoods.firstIndex(where: { $0.id == item.id }) {
            data.customFoods[index] = item
        } else {
            data.customFoods.append(item)
        }
    }

    func deleteCustomFood(id: UUID) {
        data.customFoods.removeAll { $0.id == id }
    }

    /// Нещодавно з'їдене — унікальні назви, найсвіжіші вгорі.
    func recentFoods(limit: Int = 30) -> [FoodItem] {
        var seen = Set<String>()
        var result: [FoodItem] = []
        for entry in data.diary.sorted(by: { $0.createdAt > $1.createdAt }) where !entry.isQuick {
            let key = entry.name.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(FoodItem(name: entry.name, per100: entry.per100, servingGrams: entry.grams, source: .recent))
            if result.count >= limit { break }
        }
        return result
    }

    func searchLocal(_ query: String) -> [FoodItem] {
        let words = query.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        let pool = data.customFoods + recentFoods(limit: 200) + FoodDatabase.items
        var seen = Set<String>()
        var result: [FoodItem] = []
        for item in pool {
            let haystack = (item.name + " " + (item.brand ?? "")).lowercased()
            guard words.allSatisfy({ haystack.contains($0) }) else { continue }
            if seen.insert(item.displayName.lowercased()).inserted {
                result.append(item)
            }
            if result.count >= 40 { break }
        }
        return result
    }

    // MARK: - Профіль, вага, норми

    var sortedWeights: [WeightEntry] {
        data.weights.sorted { $0.day < $1.day }
    }

    var currentWeight: Double? { sortedWeights.last?.kg }

    var goals: NutritionGoals {
        NutritionGoals.compute(profile: data.profile, weight: currentWeight ?? 70)
    }

    func setWeight(_ kg: Double, day: String) {
        guard kg > 0 else { return }
        if let index = data.weights.firstIndex(where: { $0.day == day }) {
            data.weights[index].kg = kg
        } else {
            data.weights.append(WeightEntry(day: day, kg: kg))
        }
    }

    func deleteWeight(id: UUID) {
        data.weights.removeAll { $0.id == id }
    }

    /// Зміна ваги за останні `days` днів (від найближчого запису до тієї дати).
    func weightChange(days: Int) -> Double? {
        let list = sortedWeights
        guard let last = list.last else { return nil }
        let from = DayKey.shift(last.day, days: -days)
        guard let start = list.first(where: { $0.day >= from }), start.id != last.id else { return nil }
        return last.kg - start.kg
    }

    // MARK: - Вправи

    var allExercises: [Exercise] {
        ExerciseLibrary.all + data.customExercises
    }

    func exercise(_ id: String) -> Exercise {
        allExercises.first { $0.id == id }
            ?? Exercise(id: id, name: "Вправа", muscle: .fullBody, equipment: .other)
    }

    func exerciseName(_ id: String) -> String { exercise(id).name }

    @discardableResult
    func addCustomExercise(name: String, muscle: MuscleGroup, equipment: Equipment, tip: String = "") -> Exercise {
        let exercise = Exercise(id: "custom_" + UUID().uuidString, name: name.trimmed, muscle: muscle,
                                equipment: equipment, tip: tip.trimmed, isCustom: true)
        data.customExercises.append(exercise)
        return exercise
    }

    func deleteCustomExercise(id: String) {
        data.customExercises.removeAll { $0.id == id }
    }

    static func normalize(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "ʼ", with: "'")
            .replacingOccurrences(of: "ё", with: "е")
            .split(separator: " ").joined(separator: " ")
            .trimmed
    }

    /// Знаходить вправу в бібліотеці за назвою (від ШІ) або створює власну.
    func resolveExercise(named name: String) -> String {
        let target = AppStore.normalize(name)
        if let match = allExercises.first(where: { AppStore.normalize($0.name) == target }) { return match.id }
        if let match = allExercises.first(where: {
            let candidate = AppStore.normalize($0.name)
            return target.contains(candidate) || candidate.contains(target)
        }) {
            return match.id
        }
        return addCustomExercise(name: name, muscle: MuscleGroup.guess(from: name), equipment: Equipment.guess(from: name)).id
    }

    // MARK: - Програми

    var activeProgram: WorkoutProgram? {
        data.programs.first { $0.id == data.activeProgramId } ?? data.programs.first
    }

    func saveProgram(_ program: WorkoutProgram) {
        if let index = data.programs.firstIndex(where: { $0.id == program.id }) {
            data.programs[index] = program
        } else {
            data.programs.append(program)
        }
        if data.activeProgramId == nil || !data.programs.contains(where: { $0.id == data.activeProgramId }) {
            data.activeProgramId = program.id
        }
    }

    func setActiveProgram(_ id: UUID) {
        data.activeProgramId = id
    }

    func deleteProgram(id: UUID) {
        data.programs.removeAll { $0.id == id }
        if data.activeProgramId == id { data.activeProgramId = data.programs.first?.id }
    }

    func program(from proposal: ProposedProgram) -> WorkoutProgram {
        let days = proposal.days.map { day -> ProgramDay in
            ProgramDay(name: day.name, exercises: day.exercises.map { item -> PlannedExercise in
                let low = max(1, item.repsMin)
                return PlannedExercise(exerciseId: resolveExercise(named: item.name),
                                       sets: min(max(1, item.sets), 10),
                                       repsMin: low,
                                       repsMax: max(low, item.repsMax),
                                       restSec: max(15, item.restSec),
                                       note: item.note)
            })
        }
        return WorkoutProgram(name: proposal.name, notes: proposal.notes, days: days)
    }

    // MARK: - Тренування

    var activeSession: WorkoutSession? {
        guard let id = data.activeSessionId else { return nil }
        return data.sessions.first { $0.id == id }
    }

    var finishedSessions: [WorkoutSession] {
        data.sessions
            .filter { $0.finishedAt != nil }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func session(_ id: UUID) -> WorkoutSession? {
        data.sessions.first { $0.id == id }
    }

    @discardableResult
    func startSession(day: ProgramDay?) -> WorkoutSession {
        var session = WorkoutSession(day: DayKey.today, startedAt: Date(), title: day?.name ?? "Вільне тренування", exercises: [])
        if let day {
            session.exercises = day.exercises.map {
                makeSessionExercise(exerciseId: $0.exerciseId, sets: $0.sets, repsMin: $0.repsMin,
                                    repsMax: $0.repsMax, restSec: $0.restSec, note: $0.note)
            }
        }
        data.sessions.append(session)
        data.activeSessionId = session.id
        return session
    }

    /// Підходи заповнюються вагою й повторами з минулого разу — лишається лише відмітити виконання.
    func makeSessionExercise(exerciseId: String, sets: Int, repsMin: Int, repsMax: Int, restSec: Int, note: String = "") -> SessionExercise {
        let previous = lastPerformance(of: exerciseId, excluding: nil)?.sets ?? []
        var entries: [SetEntry] = []
        for index in 0..<max(1, sets) {
            if previous.isEmpty {
                entries.append(SetEntry(weight: 0, reps: repsMin))
            } else {
                let source = previous[min(index, previous.count - 1)]
                entries.append(SetEntry(weight: source.weight, reps: source.reps))
            }
        }
        return SessionExercise(exerciseId: exerciseId, repsMin: repsMin, repsMax: repsMax, restSec: restSec, note: note, sets: entries)
    }

    func updateSession(_ session: WorkoutSession) {
        if let index = data.sessions.firstIndex(where: { $0.id == session.id }) {
            data.sessions[index] = session
        } else {
            data.sessions.append(session)
        }
    }

    func finishSession(_ session: WorkoutSession, onlyDone: Bool) {
        var finished = session
        finished.finishedAt = Date()
        finished.exercises = finished.exercises.compactMap { exercise -> SessionExercise? in
            var copy = exercise
            copy.sets = copy.sets
                .filter { onlyDone ? $0.done : ($0.done || $0.reps > 0) }
                .map { set -> SetEntry in
                    var s = set
                    s.done = true
                    return s
                }
            return copy.sets.isEmpty ? nil : copy
        }
        updateSession(finished)
        if data.activeSessionId == session.id { data.activeSessionId = nil }
    }

    func cancelSession(id: UUID) {
        data.sessions.removeAll { $0.id == id }
        if data.activeSessionId == id { data.activeSessionId = nil }
    }

    func deleteSession(id: UUID) {
        data.sessions.removeAll { $0.id == id }
        if data.activeSessionId == id { data.activeSessionId = nil }
    }

    func lastPerformance(of exerciseId: String, excluding sessionId: UUID?) -> (date: Date, sets: [SetEntry])? {
        for session in finishedSessions where session.id != sessionId {
            if let exercise = session.exercises.first(where: { $0.exerciseId == exerciseId }), !exercise.sets.isEmpty {
                return (session.startedAt, exercise.sets)
            }
        }
        return nil
    }

    static func e1rm(_ set: SetEntry) -> Double {
        guard set.reps > 0 else { return 0 }
        return set.reps == 1 ? set.weight : set.weight * (1 + Double(set.reps) / 30)
    }

    /// Порада щодо прогресії на основі минулого тренування з цією вправою.
    func progressionAdvice(exerciseId: String, repsMin: Int, repsMax: Int, excluding sessionId: UUID?) -> String? {
        guard let last = lastPerformance(of: exerciseId, excluding: sessionId) else { return nil }
        let sets = last.sets
        let summary = sets.map { "\(Fmt.one($0.weight))×\($0.reps)" }.joined(separator: ", ")
        let intro = "Минулого разу (\(DayKey.short(date: last.date))): \(summary)."
        let top = sets.map(\.weight).max() ?? 0
        guard repsMax > 0 else { return intro }

        if top == 0 {
            if sets.allSatisfy({ $0.reps >= repsMax }) {
                return intro + " Усі підходи на верхній межі — ускладни вправу або додай обтяження."
            }
            return intro + " Спробуй додати 1–2 повтори."
        }

        let topSets = sets.filter { $0.weight >= top }
        let step = exercise(exerciseId).equipment.increment
        if topSets.allSatisfy({ $0.reps >= repsMax }) {
            return intro + " Усі підходи на верхній межі — додай \(Fmt.one(step)) кг (до \(Fmt.one(top + step)) кг)."
        }
        if topSets.contains(where: { $0.reps < repsMin }) {
            return intro + " Не добрав мінімуму повторів — залиш \(Fmt.one(top)) кг або зменш вагу на 5–10%."
        }
        return intro + " Тримай \(Fmt.one(top)) кг і спробуй додати по повтору в підходах."
    }

    func history(of exerciseId: String) -> [ExercisePoint] {
        finishedSessions.reversed().compactMap { session -> ExercisePoint? in
            guard let exercise = session.exercises.first(where: { $0.exerciseId == exerciseId }) else { return nil }
            let sets = exercise.sets.filter { $0.reps > 0 }
            guard let best = sets.max(by: { AppStore.e1rm($0) < AppStore.e1rm($1) }) else { return nil }
            let volume = sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
            return ExercisePoint(date: session.startedAt,
                                 e1rm: AppStore.e1rm(best),
                                 topWeight: sets.map(\.weight).max() ?? 0,
                                 maxReps: sets.map(\.reps).max() ?? 0,
                                 volume: volume,
                                 bestSet: "\(Fmt.one(best.weight)) кг × \(best.reps)")
        }
    }

    /// Вправи, які вже виконувались, — від останньої.
    func performedExerciseIds() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for session in finishedSessions {
            for exercise in session.exercises where !seen.contains(exercise.exerciseId) {
                seen.insert(exercise.exerciseId)
                result.append(exercise.exerciseId)
            }
        }
        return result
    }

    // MARK: - Швидкий запис, рекорди, заміни

    static let quickLogTitle = "Швидкі записи"

    /// Підходи, записані сьогодні з екрана вправи (без повного тренування).
    func todayQuickSets(of exerciseId: String) -> [SetEntry] {
        guard let session = data.sessions.first(where: { $0.isQuickLog && $0.day == DayKey.today }),
              let exercise = session.exercises.first(where: { $0.exerciseId == exerciseId }) else { return [] }
        return exercise.sets
    }

    func quickLog(exerciseId: String, weight: Double, reps: Int) {
        let today = DayKey.today
        var session: WorkoutSession
        if let existing = data.sessions.first(where: { $0.isQuickLog && $0.day == today }) {
            session = existing
        } else {
            session = WorkoutSession(day: today, startedAt: Date(), title: AppStore.quickLogTitle, exercises: [])
            session.quickLog = true
        }
        let set = SetEntry(weight: weight, reps: reps, done: true)
        if let index = session.exercises.firstIndex(where: { $0.exerciseId == exerciseId }) {
            session.exercises[index].sets.append(set)
        } else {
            session.exercises.append(SessionExercise(exerciseId: exerciseId, sets: [set]))
        }
        session.finishedAt = Date()
        updateSession(session)
    }

    func deleteQuickSet(exerciseId: String, setId: UUID) {
        guard var session = data.sessions.first(where: { $0.isQuickLog && $0.day == DayKey.today }),
              let index = session.exercises.firstIndex(where: { $0.exerciseId == exerciseId }) else { return }
        session.exercises[index].sets.removeAll { $0.id == setId }
        if session.exercises[index].sets.isEmpty { session.exercises.remove(at: index) }
        if session.exercises.isEmpty {
            deleteSession(id: session.id)
        } else {
            updateSession(session)
        }
    }

    struct PersonalRecords {
        var maxWeight: Double = 0
        var maxWeightReps = 0
        var bestE1RM: Double = 0
        var maxReps = 0
        var bestVolume: Double = 0
        var sessions = 0
        var lastDate: Date?
    }

    func records(of exerciseId: String) -> PersonalRecords {
        var result = PersonalRecords()
        for session in finishedSessions {
            guard let exercise = session.exercises.first(where: { $0.exerciseId == exerciseId }) else { continue }
            let sets = exercise.sets.filter { $0.reps > 0 }
            guard !sets.isEmpty else { continue }
            result.sessions += 1
            if result.lastDate == nil { result.lastDate = session.startedAt }
            for set in sets {
                if set.weight > result.maxWeight || (set.weight == result.maxWeight && set.reps > result.maxWeightReps) {
                    result.maxWeight = set.weight
                    result.maxWeightReps = set.reps
                }
                result.bestE1RM = max(result.bestE1RM, AppStore.e1rm(set))
                result.maxReps = max(result.maxReps, set.reps)
            }
            let volume = sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
            result.bestVolume = max(result.bestVolume, volume)
        }
        return result
    }

    /// Чи є цей підхід новим рекордом ваги для вправи (у порівнянні з минулими тренуваннями).
    func isWeightRecord(_ set: SetEntry, exerciseId: String, excluding sessionId: UUID?) -> Bool {
        guard set.weight > 0, set.reps > 0 else { return false }
        var best: Double = 0
        var hasHistory = false
        for session in finishedSessions where session.id != sessionId {
            guard let exercise = session.exercises.first(where: { $0.exerciseId == exerciseId }) else { continue }
            hasHistory = true
            best = max(best, exercise.sets.map(\.weight).max() ?? 0)
        }
        return hasHistory && set.weight > best
    }

    /// Схожі вправи з бібліотеки: ті самі основні м'язи, потім допоміжні та група.
    func alternatives(for exercise: Exercise, limit: Int = 8) -> [Exercise] {
        let guide = ExerciseGuides.guide(for: exercise.id)
        let primary = Set(guide?.primary ?? [])
        let secondary = Set(guide?.secondary ?? [])
        let scored: [(Exercise, Int)] = allExercises.compactMap { candidate -> (Exercise, Int)? in
            guard candidate.id != exercise.id else { return nil }
            var score = 0
            if let other = ExerciseGuides.guide(for: candidate.id) {
                score += 3 * primary.intersection(other.primary).count
                score += secondary.intersection(other.primary).count + primary.intersection(other.secondary).count
            }
            if candidate.muscle == exercise.muscle { score += 2 }
            return score > 0 ? (candidate, score) : nil
        }
        return scored
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }
            .prefix(limit)
            .map { $0.0 }
    }

    /// Замінює вправу в дні програми (зберігає підходи й повтори).
    func replaceInProgram(programId: UUID, dayId: UUID, plannedId: UUID, with exerciseId: String) {
        guard let p = data.programs.firstIndex(where: { $0.id == programId }),
              let d = data.programs[p].days.firstIndex(where: { $0.id == dayId }),
              let e = data.programs[p].days[d].exercises.firstIndex(where: { $0.id == plannedId }) else { return }
        data.programs[p].days[d].exercises[e].exerciseId = exerciseId
    }

    /// Застосовує заміну з чату до активної програми. Повертає false, якщо вправу не знайдено.
    @discardableResult
    func applyReplacement(_ replacement: ProposedReplacement) -> Bool {
        guard let program = activeProgram,
              let p = data.programs.firstIndex(where: { $0.id == program.id }) else { return false }
        let dayTarget = AppStore.normalize(replacement.dayName)
        let oldTarget = AppStore.normalize(replacement.oldExercise)

        func matches(_ planned: PlannedExercise) -> Bool {
            let name = AppStore.normalize(exerciseName(planned.exerciseId))
            return name == oldTarget || name.contains(oldTarget) || oldTarget.contains(name)
        }

        var dayIndices = Array(data.programs[p].days.indices)
        if let exact = data.programs[p].days.firstIndex(where: { AppStore.normalize($0.name) == dayTarget }) {
            dayIndices = [exact] + dayIndices.filter { $0 != exact }
        }
        for d in dayIndices {
            if let e = data.programs[p].days[d].exercises.firstIndex(where: matches) {
                let newId = resolveExercise(named: replacement.newExercise)
                let low = max(1, replacement.repsMin)
                data.programs[p].days[d].exercises[e].exerciseId = newId
                data.programs[p].days[d].exercises[e].sets = min(max(1, replacement.sets), 10)
                data.programs[p].days[d].exercises[e].repsMin = low
                data.programs[p].days[d].exercises[e].repsMax = max(low, replacement.repsMax)
                data.programs[p].days[d].exercises[e].restSec = max(15, replacement.restSec)
                return true
            }
        }
        return false
    }

    // MARK: - Контекст для ШІ

    func aiContext() -> String {
        var lines: [String] = []
        let today = DayKey.today
        let profile = data.profile
        let goals = self.goals

        lines.append("Дані користувача (станом на \(today), \(DayKey.weekday(today))):")
        var person = "Профіль: \(profile.sex.title.lowercased()), \(profile.age) р., зріст \(Fmt.int(profile.heightCm)) см"
        if let weight = currentWeight {
            person += ", вага \(Fmt.one(weight)) кг"
        } else {
            person += ", вагу ще не внесено"
        }
        if profile.targetWeight > 0 { person += ", цільова вага \(Fmt.one(profile.targetWeight)) кг" }
        person += ". Активність: \(profile.activity.title). Мета: \(profile.goal.title.lowercased())."
        lines.append(person)
        lines.append("Денна норма: \(Fmt.int(goals.kcal)) ккал, білки \(Fmt.int(goals.protein)) г, жири \(Fmt.int(goals.fat)) г, вуглеводи \(Fmt.int(goals.carbs)) г (BMR \(Fmt.int(goals.bmr)), TDEE \(Fmt.int(goals.tdee)) ккал).")

        let eaten = totals(day: today)
        lines.append("З'їдено сьогодні: \(eaten.line).")
        for meal in Meal.allCases {
            let items = entries(day: today, meal: meal)
            guard !items.isEmpty else { continue }
            let list = items.map { entry in
                entry.isQuick ? "\(entry.name) (\(Fmt.int(entry.total.kcal)) ккал)"
                              : "\(entry.name) \(Fmt.int(entry.grams)) г (\(Fmt.int(entry.total.kcal)) ккал)"
            }.joined(separator: "; ")
            lines.append("  \(meal.title): \(list)")
        }

        var loggedDays = 0
        var sum = Nutrients.zero
        for offset in 1...7 {
            let day = DayKey.shift(today, days: -offset)
            let total = totals(day: day)
            if total.kcal > 0 {
                loggedDays += 1
                sum = sum + total
            }
        }
        if loggedDays > 0 {
            let avg = sum.scaled(1 / Double(loggedDays))
            lines.append("Середнє за попередні 7 днів (днів із записами: \(loggedDays)): \(avg.line).")
        }

        let weights = sortedWeights.suffix(12)
        if !weights.isEmpty {
            lines.append("Вага (останні записи): " + weights.map { "\($0.day): \(Fmt.one($0.kg))" }.joined(separator: "; "))
        }

        if let program = activeProgram {
            lines.append("Активна програма «\(program.name)»" + (program.notes.isEmpty ? ":" : " (\(program.notes)):"))
            for day in program.days {
                let list = day.exercises.map { "\(exerciseName($0.exerciseId)) \($0.sets)×\($0.repsText), відпочинок \($0.restSec) с" }
                    .joined(separator: "; ")
                lines.append("  \(day.name): \(list.isEmpty ? "порожньо" : list)")
            }
            if data.programs.count > 1 {
                lines.append("Інші збережені програми: " + data.programs.filter { $0.id != program.id }.map(\.name).joined(separator: ", "))
            }
        } else {
            lines.append("Програми тренувань ще немає.")
        }

        let recent = finishedSessions.prefix(6)
        if recent.isEmpty {
            lines.append("Завершених тренувань ще немає.")
        } else {
            lines.append("Останні тренування:")
            for session in recent {
                let list = session.exercises.map { exercise in
                    let sets = exercise.sets.map { "\(Fmt.one($0.weight))×\($0.reps)" }.joined(separator: ", ")
                    return "\(exerciseName(exercise.exerciseId)): \(sets)"
                }.joined(separator: "; ")
                lines.append("  \(session.day) «\(session.title)»: \(list)")
            }
        }

        let library = allExercises.map(\.name).joined(separator: ", ")
        lines.append("Бібліотека вправ застосунку: \(library).")
        return lines.joined(separator: "\n")
    }
}
