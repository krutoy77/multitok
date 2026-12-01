import SwiftUI
import UIKit

// MARK: - Кольори

enum Theme {
    static let corner: CGFloat = 26
    static let green = Color(red: 0.16, green: 0.78, blue: 0.42)
    static let teal = Color(red: 0.05, green: 0.62, blue: 0.60)
    static let brand = LinearGradient(colors: [green, teal], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Meal {
    var color: Color {
        switch self {
        case .breakfast: return .orange
        case .lunch: return .green
        case .dinner: return .indigo
        case .snack: return .pink
        }
    }
}

extension MuscleGroup {
    var symbol: String {
        switch self {
        case .chest: return "figure.strengthtraining.traditional"
        case .back: return "figure.rower"
        case .legs: return "figure.step.training"
        case .glutes: return "figure.cross.training"
        case .shoulders: return "figure.arms.open"
        case .biceps, .triceps: return "dumbbell.fill"
        case .abs: return "figure.core.training"
        case .fullBody: return "figure.mixed.cardio"
        }
    }

    var color: Color {
        switch self {
        case .chest: return .red
        case .back: return .blue
        case .legs: return .orange
        case .glutes: return .pink
        case .shoulders: return .purple
        case .biceps: return .teal
        case .triceps: return .cyan
        case .abs: return .yellow
        case .fullBody: return .gray
        }
    }
}

// MARK: - Фон

/// М'який кольоровий фон: на ньому «рідке скло» карток виглядає найкраще.
struct AppBackground: View {
    @Environment(\.colorScheme) var scheme

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            if #available(iOS 18.0, *) {
                MeshGradient(
                    width: 3, height: 3,
                    points: [
                        [0, 0], [0.5, 0], [1, 0],
                        [0, 0.45], [0.55, 0.4], [1, 0.5],
                        [0, 1], [0.5, 1], [1, 1]
                    ],
                    colors: [
                        .mint, .green, .teal,
                        Color(.systemGroupedBackground), Color(.systemGroupedBackground), .cyan,
                        Color(.systemGroupedBackground), .indigo, Color(.systemGroupedBackground)
                    ]
                )
                .opacity(scheme == .dark ? 0.32 : 0.22)
            } else {
                LinearGradient(colors: [Color.mint.opacity(0.25), Color.clear, Color.indigo.opacity(0.12)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Скло, кнопки, ефекти

/// Картка зі «склом» iOS 26+ (Liquid Glass); на старших системах — матеріал із тонкою рамкою.
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = Theme.corner
    var tint: Color? = nil

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(tint == nil ? Glass.regular : Glass.regular.tint(tint!.opacity(0.35)),
                                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background((tint ?? Color.clear).opacity(0.18), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Color.white.opacity(0.18)))
            .shadow(color: Color.black.opacity(0.06), radius: 12, y: 6)
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = Theme.corner, tint: Color? = nil) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, tint: tint))
    }

    /// Головна кнопка: «скляна» з кольором (iOS 26+) або звичайна заповнена.
    @ViewBuilder
    func primaryButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
        #else
        self.buttonStyle(.borderedProminent)
        #endif
    }

    /// Другорядна кнопка: прозоре скло (iOS 26+) або звичайна з рамкою.
    @ViewBuilder
    func secondaryButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
        #else
        self.buttonStyle(.bordered)
        #endif
    }

    /// Панель вкладок ховається при прокручуванні вниз (iOS 26+).
    @ViewBuilder
    func minimizingTabBar() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Картки плавно зменшуються й тьмяніють біля країв під час прокручування.
    func cardScrollEffect() -> some View {
        scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .opacity(phase.isIdentity ? 1 : 0.8)
                .scaleEffect(phase.isIdentity ? 1 : 0.96)
        }
    }

    /// Фон усього екрана для списків і форм.
    func appBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(AppBackground())
    }
}

/// Заголовок секції на екранах-картках.
struct SectionTitle: View {
    let title: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(Theme.green)
            }
            Text(title).font(.title3.weight(.bold))
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }
}

/// Круглий значок із градієнтом.
struct IconBadge: View {
    let systemImage: String
    var color: Color = Theme.green
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [color.opacity(0.85), color], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Circle()
            )
            .shadow(color: color.opacity(0.35), radius: 6, y: 3)
    }
}

// MARK: - Ілюстрації вправ

/// Фото вправ (початкова й кінцева позиції) з відкритої бази Free Exercise DB (суспільне надбання).
enum ExerciseArt {
    static func frames(for exerciseId: String) -> [String] {
        let names = ["ex_\(exerciseId)_0", "ex_\(exerciseId)_1"]
        return UIImage(named: names[0]) == nil ? [] : names
    }

    static func hasArt(_ exerciseId: String) -> Bool { !frames(for: exerciseId).isEmpty }
}

/// Маленька картинка вправи для списків; для власних вправ — значок групи м'язів.
struct ExerciseThumb: View {
    let exercise: Exercise
    var width: CGFloat = 58
    var height: CGFloat = 44

    var body: some View {
        let frames = ExerciseArt.frames(for: exercise.id)
        Group {
            if let last = frames.last {
                Image(last)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [exercise.muscle.color.opacity(0.55), exercise.muscle.color],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: exercise.muscle.symbol)
                        .font(.system(size: height * 0.45, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Анімована демонстрація: фото початкової та кінцевої позиції плавно змінюють одне одне.
struct ExerciseDemo: View {
    let exercise: Exercise
    @State var frame = 0
    @State var playing = true

    var body: some View {
        let frames = ExerciseArt.frames(for: exercise.id)
        ZStack(alignment: .bottomLeading) {
            if frames.isEmpty {
                ZStack {
                    LinearGradient(colors: [exercise.muscle.color.opacity(0.5), exercise.muscle.color],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(spacing: 8) {
                        Image(systemName: exercise.muscle.symbol)
                            .font(.system(size: 56, weight: .semibold))
                            .symbolEffect(.pulse)
                        Text("Для цієї вправи немає фото")
                            .font(.footnote)
                    }
                    .foregroundStyle(.white)
                }
                .frame(height: 200)
            } else {
                ZStack {
                    ForEach(frames.indices, id: \.self) { index in
                        Image(frames[index])
                            .resizable()
                            .scaledToFit()
                            .opacity(frame == index ? 1 : 0)
                    }
                }
                .animation(.easeInOut(duration: 0.6), value: frame)
                Text(frame == 0 ? "Старт" : "Фініш")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassCard(cornerRadius: 12)
                    .padding(10)
                    .contentTransition(.opacity)
                    .animation(.easeInOut, value: frame)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { playing.toggle() }
        .task(id: playing) {
            guard playing, frames.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                if Task.isCancelled { break }
                frame = (frame + 1) % frames.count
            }
        }
    }
}

// MARK: - Анімації

/// Смуга «сканування», що бігає по фото, поки ШІ аналізує страву.
struct ScanningOverlay: View {
    @State var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            LinearGradient(colors: [Color.clear, Theme.green.opacity(0.6), Color.clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
                .offset(y: phase * (geo.size.height + 90) - 90)
        }
        .clipped()
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }
}

/// Три крапки «друкує…».
struct TypingDots: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.title2.weight(.bold))
            .symbolEffect(.variableColor.iterative.reversing)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassCard(cornerRadius: 20)
    }
}
