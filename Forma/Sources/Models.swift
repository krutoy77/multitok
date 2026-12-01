import Foundation

// MARK: - Дати та форматування

/// День зберігається рядком «yyyy-MM-dd» у місцевому часовому поясі — так записи не «з'їжджають» між днями.
enum DayKey {
    static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let prettyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "uk_UA")
        f.dateFormat = "d MMMM, EEEE"
        return f
    }()

    static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "uk_UA")
        f.dateFormat = "d MMM"
        return f
    }()

    static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "uk_UA")
        f.dateFormat = "EE"
        return f
    }()

    static func key(_ date: Date) -> String { keyFormatter.string(from: date) }
    static var today: String { key(Date()) }
    static func date(_ key: String) -> Date { keyFormatter.date(from: key) ?? Date() }

    static func shift(_ key: String, days: Int) -> String {
        let start = date(key)
        let moved = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
        return self.key(moved)
    }

    static func pretty(_ key: String) -> String {
        if key == today { return "Сьогодні" }
        if key == shift(today, days: -1) { return "Учора" }
        if key == shift(today, days: 1) { return "Завтра" }
        return prettyFormatter.string(from: date(key))
    }

    static func short(_ key: String) -> String { shortFormatter.string(from: date(key)) }
    static func short(date: Date) -> String { shortFormatter.string(from: date) }
    static func weekday(_ key: String) -> String { weekdayFormatter.string(from: date(key)) }
}

enum Fmt {
    static func int(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        return String(Int(value.rounded()))
    }

    /// Одна цифра після крапки, але без «.0»: 62.5 → «62.5», 60.0 → «60».
    static func one(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%.1f", rounded)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes < 60 { return "\(minutes) хв" }
        return "\(minutes / 60) год \(minutes % 60) хв"
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - Харчування

struct Nutrients: Codable, Hashable {
    var kcal: Double = 0
    var protein: Double = 0
    var fat: Double = 0
    var carbs: Double = 0

    static let zero = Nutrients()

    func scaled(_ factor: Double) -> Nutrients {
        Nutrients(kcal: kcal * factor, protein: protein * factor, fat: fat * factor, carbs: carbs * factor)
    }

    static func + (lhs: Nutrients, rhs: Nutrients) -> Nutrients {
        Nutrients(kcal: lhs.kcal + rhs.kcal,
                  protein: lhs.protein + rhs.protein,
                  fat: lhs.fat + rhs.fat,
                  carbs: lhs.carbs + rhs.carbs)
    }

    /// «250 ккал · Б 20 · Ж 10 · В 15»
    var line: String {
        "\(Fmt.int(kcal)) ккал · Б \(Fmt.one(protein)) · Ж \(Fmt.one(fat)) · В \(Fmt.one(carbs))"
    }
}

enum Meal: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: return "Сніданок"
        case .lunch: return "Обід"
        case .dinner: return "Вечеря"
        case .snack: return "Перекуси"
        }
    }

    var icon: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .dinner: return "moon.stars"
        case .snack: return "carrot"
        }
    }

    /// Прийом їжі, який логічно підставити зараз.
    static var forNow: Meal {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 4..<11: return .breakfast
        case 11..<16: return .lunch
        case 16..<21: return .dinner
        default: return .snack
        }
    }
}

enum FoodSource: String, Codable {
    case builtIn, custom, openFoodFacts, ai, recent
}

/// Продукт із харчовою цінністю на 100 г.
struct FoodItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var brand: String? = nil
    var per100: Nutrients
    var servingGrams: Double? = nil
    var barcode: String? = nil
    var source: FoodSource = .custom

    var displayName: String {
        if let brand, !brand.isEmpty { return "\(name) (\(brand))" }
        return name
    }
}

/// Оцінка страви чи продукту від ШІ: бал, плюси й мінуси.
struct FoodRating: Codable, Hashable {
    var score: Int
    var verdict: String
    var pros: [String]
    var cons: [String]
    var tip: String

    var scoreTitle: String {
        switch score {
        case 8...: return "Чудовий вибір"
        case 6...7: return "Непогано"
        case 4...5: return "Так собі"
        default: return "Краще обмежити"
        }
    }
}

/// Запис у щоденнику: знімок харчової цінності на момент додавання.
struct DiaryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var day: String
    var meal: Meal
    var name: String
    var grams: Double
    var per100: Nutrients
    var createdAt = Date()
    /// «Швидке додавання»: per100 тут — уже готові значення на всю порцію, грами не показуємо.
    var quick: Bool? = nil
    var rating: FoodRating? = nil

    var total: Nutrients { per100.scaled(grams / 100) }
    var isQuick: Bool { quick ?? false }
}

// MARK: - Профіль і цілі

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female
    var id: String { rawValue }
    var title: String { self == .male ? "Чоловік" : "Жінка" }
}

enum Activity: String, Codable, CaseIterable, Identifiable {
    case sedentary, light, moderate, high, extreme
    var id: String { rawValue }

    var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .high: return 1.725
        case .extreme: return 1.9
        }
    }

    var title: String {
        switch self {
        case .sedentary: return "Мінімальна (сидяча робота)"
        case .light: return "Легка (1–3 тренування/тиж)"
        case .moderate: return "Середня (3–5 тренувань/тиж)"
        case .high: return "Висока (6–7 тренувань/тиж)"
        case .extreme: return "Дуже висока (фізична праця + спорт)"
        }
    }
}

enum Goal: String, Codable, CaseIterable, Identifiable {
    case lose, maintain, gain
    var id: String { rawValue }

    var title: String {
        switch self {
        case .lose: return "Схуднути"
        case .maintain: return "Тримати вагу"
        case .gain: return "Набрати масу"
        }
    }

    var kcalFactor: Double {
        switch self {
        case .lose: return 0.85
        case .maintain: return 1.0
        case .gain: return 1.1
        }
    }

    var proteinPerKg: Double {
        switch self {
        case .lose: return 2.0
        case .maintain: return 1.6
        case .gain: return 1.8
        }
    }
}

struct Profile: Codable, Hashable {
    var sex: Sex = .male
    var age: Int = 25
    var heightCm: Double = 175
    var activity: Activity = .moderate
    var goal: Goal = .maintain
    var targetWeight: Double = 0
    var useCustomGoals = false
    var customKcal: Double = 0
    var customProtein: Double = 0
    var customFat: Double = 0
    var customCarbs: Double = 0
}

struct NutritionGoals {
    var kcal: Double
    var protein: Double
    var fat: Double
    var carbs: Double
    var bmr: Double
    var tdee: Double

    var asNutrients: Nutrients { Nutrients(kcal: kcal, protein: protein, fat: fat, carbs: carbs) }

    /// Формула Міффліна — Сан-Жеора, далі множник активності та корекція під ціль.
    static func compute(profile p: Profile, weight w: Double) -> NutritionGoals {
        let base = 10 * w + 6.25 * p.heightCm - 5 * Double(p.age)
        let bmr = p.sex == .male ? base + 5 : base - 161
        let tdee = bmr * p.activity.factor
        let custom = p.useCustomGoals

        var kcal = (tdee * p.goal.kcalFactor).rounded()
        if custom && p.customKcal > 0 { kcal = p.customKcal }

        var protein = min(w * p.goal.proteinPerKg, kcal * 0.35 / 4).rounded()
        if custom && p.customProtein > 0 { protein = p.customProtein }

        var fat = min(max(w * 0.9, kcal * 0.2 / 9), kcal * 0.3 / 9).rounded()
        if custom && p.customFat > 0 { fat = p.customFat }

        var carbs = max(0, (kcal - protein * 4 - fat * 9) / 4).rounded()
        if custom && p.customCarbs > 0 { carbs = p.customCarbs }

        return NutritionGoals(kcal: kcal, protein: protein, fat: fat, carbs: carbs, bmr: bmr.rounded(), tdee: tdee.rounded())
    }
}

struct WeightEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var day: String
    var kg: Double
}

// MARK: - Тренування

enum MuscleGroup: String, Codable, CaseIterable, Identifiable {
    case chest, back, legs, glutes, shoulders, biceps, triceps, abs, fullBody
    var id: String { rawValue }

    var title: String {
        switch self {
        case .chest: return "Груди"
        case .back: return "Спина"
        case .legs: return "Ноги"
        case .glutes: return "Сідниці"
        case .shoulders: return "Плечі"
        case .biceps: return "Біцепс"
        case .triceps: return "Трицепс"
        case .abs: return "Прес"
        case .fullBody: return "Інше"
        }
    }

    static func guess(from name: String) -> MuscleGroup {
        let n = name.lowercased()
        let rules: [(String, MuscleGroup)] = [
            ("груд", .chest), ("жим леж", .chest), ("віджиман", .chest), ("метелик", .chest),
            ("спин", .back), ("тяга", .back), ("підтяг", .back),
            ("присід", .legs), ("ніг", .legs), ("випад", .legs), ("литк", .legs), ("стегн", .legs),
            ("сідни", .glutes), ("міст", .glutes),
            ("плеч", .shoulders), ("дельт", .shoulders), ("мах", .shoulders), ("армійськ", .shoulders),
            ("біцепс", .biceps), ("згинання рук", .biceps), ("молотк", .biceps),
            ("трицепс", .triceps), ("французьк", .triceps), ("розгинання рук", .triceps),
            ("прес", .abs), ("скручуван", .abs), ("планк", .abs)
        ]
        for (fragment, group) in rules where n.contains(fragment) { return group }
        return .fullBody
    }
}

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell, dumbbell, machine, cable, bodyweight, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .barbell: return "Штанга"
        case .dumbbell: return "Гантелі"
        case .machine: return "Тренажер"
        case .cable: return "Блок / кросовер"
        case .bodyweight: return "Власна вага"
        case .other: return "Інше"
        }
    }

    /// Звичайний крок збільшення ваги.
    var increment: Double {
        switch self {
        case .barbell: return 2.5
        case .dumbbell: return 2
        case .machine, .cable: return 5
        case .bodyweight, .other: return 2.5
        }
    }

    static func guess(from name: String) -> Equipment {
        let n = name.lowercased()
        if n.contains("штанг") || n.contains("гриф") { return .barbell }
        if n.contains("гантел") { return .dumbbell }
        if n.contains("тренажер") || n.contains("машин") || n.contains("смит") || n.contains("сміт") { return .machine }
        if n.contains("блок") || n.contains("кросовер") || n.contains("канат") { return .cable }
        if n.contains("віджиман") || n.contains("підтягуван") || n.contains("планк") { return .bodyweight }
        return .other
    }
}

struct Exercise: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var muscle: MuscleGroup
    var equipment: Equipment
    var tip: String = ""
    var isCustom = false
}

struct PlannedExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var exerciseId: String
    var sets: Int
    var repsMin: Int
    var repsMax: Int
    var restSec: Int
    var note: String = ""

    var repsText: String { repsMin == repsMax ? "\(repsMin)" : "\(repsMin)–\(repsMax)" }
}

struct ProgramDay: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var exercises: [PlannedExercise]
}

struct WorkoutProgram: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var notes: String = ""
    var days: [ProgramDay]

    var exerciseCount: Int { days.reduce(0) { $0 + $1.exercises.count } }

    /// Копія з новими ідентифікаторами (щоб шаблон можна було додати кілька разів).
    func cloned() -> WorkoutProgram {
        WorkoutProgram(name: name, notes: notes, days: days.map { day in
            ProgramDay(name: day.name, exercises: day.exercises.map { ex in
                PlannedExercise(exerciseId: ex.exerciseId, sets: ex.sets, repsMin: ex.repsMin,
                                repsMax: ex.repsMax, restSec: ex.restSec, note: ex.note)
            })
        })
    }
}

struct SetEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var weight: Double
    var reps: Int
    var done = false
}

struct SessionExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var exerciseId: String
    var repsMin: Int = 0
    var repsMax: Int = 0
    var restSec: Int = 90
    var note: String = ""
    var sets: [SetEntry]
}

struct WorkoutSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var day: String
    var startedAt: Date
    var finishedAt: Date? = nil
    var title: String
    var exercises: [SessionExercise]
    /// Записи з екрана вправи без повного тренування.
    var quickLog: Bool? = nil

    var isQuickLog: Bool { quickLog ?? false }

    var volume: Double {
        exercises.reduce(0) { sum, ex in
            sum + ex.sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
        }
    }

    var duration: TimeInterval? {
        guard let finishedAt else { return nil }
        return finishedAt.timeIntervalSince(startedAt)
    }
}

struct ExercisePoint: Identifiable {
    let id = UUID()
    let date: Date
    let e1rm: Double
    let topWeight: Double
    let maxReps: Int
    let volume: Double
    let bestSet: String
}

// MARK: - Усі дані застосунку

struct AppData: Codable, Equatable {
    var profile = Profile()
    var diary: [DiaryEntry] = []
    var customFoods: [FoodItem] = []
    var weights: [WeightEntry] = []
    var customExercises: [Exercise] = []
    var programs: [WorkoutProgram] = []
    var activeProgramId: UUID? = nil
    var sessions: [WorkoutSession] = []
    var activeSessionId: UUID? = nil

    enum CodingKeys: String, CodingKey {
        case profile, diary, customFoods, weights, customExercises, programs, activeProgramId, sessions, activeSessionId
    }

    init() {}

    /// Кожен розділ читається окремо: якщо щось одне пошкоджене, решта даних не пропадає.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profile = (try? c.decodeIfPresent(Profile.self, forKey: .profile)) ?? Profile()
        diary = (try? c.decodeIfPresent([DiaryEntry].self, forKey: .diary)) ?? []
        customFoods = (try? c.decodeIfPresent([FoodItem].self, forKey: .customFoods)) ?? []
        weights = (try? c.decodeIfPresent([WeightEntry].self, forKey: .weights)) ?? []
        customExercises = (try? c.decodeIfPresent([Exercise].self, forKey: .customExercises)) ?? []
        programs = (try? c.decodeIfPresent([WorkoutProgram].self, forKey: .programs)) ?? []
        activeProgramId = (try? c.decodeIfPresent(UUID.self, forKey: .activeProgramId)) ?? nil
        sessions = (try? c.decodeIfPresent([WorkoutSession].self, forKey: .sessions)) ?? []
        activeSessionId = (try? c.decodeIfPresent(UUID.self, forKey: .activeSessionId)) ?? nil
    }
}
