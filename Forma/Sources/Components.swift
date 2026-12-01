import SwiftUI
import UIKit

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// Inline-Markdown (жирний, курсив, посилання) зі збереженням переносів рядків.
func markdown(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
}

enum MacroColor {
    static let kcal = Color.green
    static let protein = Color.blue
    static let fat = Color.orange
    static let carbs = Color.purple
}

// MARK: - Числові поля

/// Поле для дробових чисел: оновлює значення одразу під час введення, розуміє і кому, і крапку.
struct DecimalField: View {
    let placeholder: String
    @Binding var value: Double
    @State var text = ""
    @FocusState var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .focused($focused)
            .onAppear { text = DecimalField.format(value) }
            .onChange(of: text) { _, newValue in
                let cleaned = newValue.replacingOccurrences(of: ",", with: ".").trimmed
                if cleaned.isEmpty {
                    if value != 0 { value = 0 }
                } else if let parsed = Double(cleaned), parsed != value {
                    value = parsed
                }
            }
            .onChange(of: value) { _, newValue in
                if !focused { text = DecimalField.format(newValue) }
            }
    }

    static func format(_ value: Double) -> String {
        guard value != 0 else { return "" }
        return Fmt.one(value)
    }
}

struct IntField: View {
    let placeholder: String
    @Binding var value: Int
    @State var text = ""
    @FocusState var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.numberPad)
            .focused($focused)
            .onAppear { text = value == 0 ? "" : String(value) }
            .onChange(of: text) { _, newValue in
                let digits = newValue.filter(\.isNumber)
                if digits.isEmpty {
                    if value != 0 { value = 0 }
                } else if let parsed = Int(digits), parsed != value {
                    value = parsed
                }
            }
            .onChange(of: value) { _, newValue in
                if !focused { text = newValue == 0 ? "" : String(newValue) }
            }
    }
}

/// Рядок форми «назва … [число] одиниця».
struct NumberRow: View {
    let title: String
    @Binding var value: Double
    var unit: String = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            DecimalField(placeholder: "0", value: $value)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            if !unit.isEmpty {
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Калорії та БЖВ

struct CalorieRing: View {
    let eaten: Double
    let goal: Double
    var lineWidth: CGFloat = 14
    @State var shown: Double = 0

    private var progress: Double { goal > 0 ? min(eaten / goal, 1) : 0 }
    private var over: Bool { goal > 0 && eaten > goal }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(
                    AngularGradient(colors: over ? [Color.orange, Color.red, Color.orange]
                                                 : [Color.mint, Theme.green, Theme.teal, Color.mint],
                                    center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: (over ? Color.orange : Theme.green).opacity(0.45), radius: 8)
            VStack(spacing: 0) {
                Text(Fmt.int(abs(goal - eaten)))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: eaten))
                    .animation(.snappy, value: eaten)
                Text(over ? "понад норму" : "залишилось")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 1.1, dampingFraction: 0.8).delay(0.1)) { shown = progress }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { shown = newValue }
        }
    }
}

struct MacroBar: View {
    let title: String
    let value: Double
    let goal: Double
    let color: Color
    @State var shown: Double = 0

    private var fraction: Double { goal > 0 ? min(max(value / goal, 0), 1) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                Text("\(Fmt.int(value)) / \(Fmt.int(goal)) г")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: value))
                    .animation(.snappy, value: value)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(colors: [color.opacity(0.65), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(geo.size.width * shown, shown > 0 ? 8 : 0))
                }
            }
            .frame(height: 8)
        }
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.2)) { shown = fraction }
        }
        .onChange(of: fraction) { _, newValue in
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { shown = newValue }
        }
    }
}

struct DaySummaryCard: View {
    let totals: Nutrients
    let goals: NutritionGoals

    var body: some View {
        HStack(spacing: 20) {
            CalorieRing(eaten: totals.kcal, goal: goals.kcal)
                .frame(width: 122, height: 122)
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(Color.orange)
                        .symbolEffect(.bounce, value: totals.kcal)
                    Text("\(Fmt.int(totals.kcal)) з \(Fmt.int(goals.kcal)) ккал")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: totals.kcal))
                        .animation(.snappy, value: totals.kcal)
                }
                MacroBar(title: "Білки", value: totals.protein, goal: goals.protein, color: MacroColor.protein)
                MacroBar(title: "Жири", value: totals.fat, goal: goals.fat, color: MacroColor.fat)
                MacroBar(title: "Вуглеводи", value: totals.carbs, goal: goals.carbs, color: MacroColor.carbs)
            }
        }
        .padding(18)
        .glassCard()
    }
}

/// Компактний підсумок «ккал · Б · Ж · В».
struct NutrientsSummary: View {
    let nutrients: Nutrients

    var body: some View {
        HStack(spacing: 0) {
            cell(Fmt.int(nutrients.kcal), "ккал", MacroColor.kcal)
            cell(Fmt.one(nutrients.protein), "білки", MacroColor.protein)
            cell(Fmt.one(nutrients.fat), "жири", MacroColor.fat)
            cell(Fmt.one(nutrients.carbs), "вуглев.", MacroColor.carbs)
        }
    }

    private func cell(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit().foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct FoodRow: View {
    let item: FoodItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
                .foregroundStyle(.primary)
                .lineLimit(2)
            HStack(spacing: 6) {
                if let brand = item.brand, !brand.isEmpty {
                    Text(brand).lineLimit(1)
                }
                Text("\(Fmt.int(item.per100.kcal)) ккал / 100 г")
                Text("Б \(Fmt.one(item.per100.protein)) · Ж \(Fmt.one(item.per100.fat)) · В \(Fmt.one(item.per100.carbs))")
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Камера та системні екрани

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Кнопка «Готово» над цифровою клавіатурою (на ній немає клавіші «Return»).
struct KeyboardDoneToolbar: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово") { hideKeyboard() }
            }
        }
    }
}

extension View {
    func keyboardDoneButton() -> some View { modifier(KeyboardDoneToolbar()) }
}
