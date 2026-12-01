import PhotosUI
import SwiftUI

struct ChatView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var chat: ChatStore
    @EnvironmentObject var router: AppRouter
    @State var input = ""
    @State var attachment: UIImage? = nil
    @State var photoItem: PhotosPickerItem? = nil
    @State var showCamera = false
    @State var showClear = false

    let suggestions = [
        "Оціни мій раціон за сьогодні. Чого не вистачає?",
        "Що з'їсти на вечерю, щоб добрати білок?",
        "Покращ мою програму тренувань",
        "Заміни в програмі жим лежачи на щось схоже",
        "Поясни техніку станової тяги",
        "Я з'їв 2 яйця і тост з маслом — запиши на сніданок"
    ]

    private var canSend: Bool {
        !chat.isSending && (!input.trimmed.isEmpty || attachment != nil)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !router.hasAIKey {
                    noKeyBanner
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if chat.messages.isEmpty {
                                intro
                            }
                            ForEach(chat.messages) { message in
                                MessageBubble(message: message)
                                    .id(message.id)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: message.role == .user ? .bottomTrailing : .bottomLeading)),
                                        removal: .opacity))
                            }
                            if chat.isSending {
                                TypingDots()
                                    .id("typing")
                                    .transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity))
                            }
                        }
                        .padding()
                        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: chat.messages.count)
                        .animation(.snappy, value: chat.isSending)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear { scrollToBottom(proxy, animated: false) }
                    .onChange(of: chat.messages.count) { _, _ in scrollToBottom(proxy, animated: true) }
                    .onChange(of: chat.isSending) { _, _ in scrollToBottom(proxy, animated: true) }
                }
                inputBar
            }
            .background(AppBackground())
            .navigationTitle("Помічник")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showClear = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(chat.messages.isEmpty || chat.isSending)
                }
            }
            .confirmationDialog("Очистити історію чату?", isPresented: $showClear, titleVisibility: .visible) {
                Button("Очистити", role: .destructive) { chat.clear() }
            }
            .onAppear { consumePending() }
            .onChange(of: router.pendingPrompt) { _, _ in consumePending() }
            .onChange(of: photoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        attachment = image
                    }
                    photoItem = nil
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in attachment = image }
                    .ignoresSafeArea()
            }
        }
    }

    private var noKeyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill").foregroundStyle(.orange)
            Text("Щоб помічник працював, додайте API-ключ Claude у Профілі.")
                .font(.footnote)
            Spacer()
            Button("Відкрити") { router.tab = .profile }
                .font(.footnote.bold())
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconBadge(systemImage: "sparkles", color: Theme.green, size: 44)
                    .symbolEffect(.pulse)
                Text("Ваш помічник з харчування й тренувань")
                    .font(.headline)
            }
            Text("Він бачить ваш щоденник, норми, вагу, програму та останні тренування. Може оцінити страву на фото, записати їжу, скласти чи змінити програму, пояснити техніку.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    send(text: suggestion)
                } label: {
                    Text(suggestion)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .glassCard(cornerRadius: 18)
                }
                .buttonStyle(.plain)
                .disabled(chat.isSending)
            }
        }
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let attachment {
                HStack(alignment: .top) {
                    Image(uiImage: attachment)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Button {
                        self.attachment = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    showCamera = true
                } label: {
                    Image(systemName: "camera").font(.title3).frame(width: 30, height: 30)
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo").font(.title3).frame(width: 30, height: 30)
                }
                TextField("Запитайте про їжу чи тренування…", text: $input, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.vertical, 6)
                Button {
                    send(text: nil)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .symbolEffect(.bounce, value: chat.messages.count)
                }
                .disabled(!canSend)
                .animation(.snappy, value: canSend)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassCard(cornerRadius: 26)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func send(text: String?) {
        let message = text ?? input
        var jpeg: Data? = nil
        if text == nil {
            if let attachment { jpeg = ImageTools.jpeg(attachment, maxSide: 1280, quality: 0.75) }
            input = ""
            attachment = nil
        }
        Task { await chat.send(text: message, imageJPEG: jpeg, store: store) }
    }

    private func consumePending() {
        guard let prompt = router.pendingPrompt else { return }
        router.pendingPrompt = nil
        send(text: prompt)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            if chat.isSending {
                proxy.scrollTo("typing", anchor: .bottom)
            } else if let last = chat.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
        if animated {
            withAnimation { action() }
        } else {
            action()
        }
    }
}

struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool { message.role == .user }


    var body: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
            if let data = message.imageJPEG, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            if !message.text.isEmpty {
                if isUser {
                    Text(markdown(message.text))
                        .textSelection(.enabled)
                        .padding(12)
                        .foregroundStyle(Color.white)
                        .background(Theme.brand, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: Theme.green.opacity(0.3), radius: 8, y: 4)
                } else {
                    Text(markdown(message.text))
                        .textSelection(.enabled)
                        .padding(14)
                        .glassCard(cornerRadius: 20, tint: message.isError ? Color.red : nil)
                }
            }
            ForEach(message.cards) { card in
                ChatCardView(card: card, messageId: message.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .padding(isUser ? .leading : .trailing, 40)
    }
}

struct ChatCardView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var chat: ChatStore
    let card: ChatCard
    let messageId: UUID
    @State var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let program = card.program {
                programContent(program)
            }
            if let food = card.food {
                foodContent(food)
            }
            if let replacement = card.replacement {
                replacementContent(replacement)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 22, tint: Theme.green)
        .animation(.snappy, value: card.applied)
    }

    @ViewBuilder
    private func programContent(_ program: ProposedProgram) -> some View {
        Label(program.name, systemImage: "dumbbell.fill").font(.headline)
        if !program.notes.isEmpty {
            Text(program.notes).font(.footnote).foregroundStyle(.secondary)
        }
        ForEach(Array(program.days.enumerated()), id: \.offset) { _, day in
            VStack(alignment: .leading, spacing: 2) {
                Text(day.name).font(.subheadline.bold())
                ForEach(Array(day.exercises.enumerated()), id: \.offset) { _, item in
                    Text("• \(item.name) — \(item.sets)×\(ChatCardView.reps(item))")
                        .font(.caption)
                }
            }
        }
        Button {
            let saved = store.program(from: program)
            store.saveProgram(saved)
            store.setActiveProgram(saved.id)
            chat.markApplied(cardId: card.id, in: messageId)
        } label: {
            Label(card.applied ? "Програму збережено" : "Зберегти й зробити активною",
                  systemImage: card.applied ? "checkmark" : "square.and.arrow.down")
                .frame(maxWidth: .infinity)
        }
        .primaryButton()
        .disabled(card.applied)
    }

    @ViewBuilder
    private func foodContent(_ food: ProposedFood) -> some View {
        let total = food.items.reduce(Nutrients.zero) { $0 + $1.per100.scaled($1.grams / 100) }
        Label("Записати: \(food.mealValue.title)", systemImage: "fork.knife").font(.headline)
        ForEach(Array(food.items.enumerated()), id: \.offset) { _, item in
            HStack {
                Text("\(item.name), \(Fmt.int(item.grams)) г").font(.subheadline)
                Spacer()
                Text("\(Fmt.int(item.per100.kcal * item.grams / 100)) ккал")
                    .font(.subheadline)
                    .monospacedDigit()
            }
        }
        Text("Разом: " + total.line).font(.caption).foregroundStyle(.secondary)
        Button {
            for item in food.items {
                store.addEntry(DiaryEntry(day: DayKey.today, meal: food.mealValue, name: item.name,
                                          grams: item.grams, per100: item.per100))
            }
            chat.markApplied(cardId: card.id, in: messageId)
        } label: {
            Label(card.applied ? "Додано в щоденник" : "Додати в щоденник (сьогодні)",
                  systemImage: card.applied ? "checkmark" : "plus.circle")
                .frame(maxWidth: .infinity)
        }
        .primaryButton()
        .disabled(card.applied)
    }

    @ViewBuilder
    private func replacementContent(_ replacement: ProposedReplacement) -> some View {
        Label("Заміна вправи · \(replacement.dayName)", systemImage: "arrow.triangle.2.circlepath").font(.headline)
        HStack(alignment: .top, spacing: 10) {
            exerciseMini(replacement.oldExercise)
            Image(systemName: "arrow.right")
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.top, 26)
            exerciseMini(replacement.newExercise)
        }
        Text("\(replacement.sets) × \(ChatCardView.reps(min: replacement.repsMin, max: replacement.repsMax)) · відпочинок \(replacement.restSec) с")
            .font(.caption.weight(.semibold))
        if !replacement.reason.isEmpty {
            Text(replacement.reason).font(.footnote).foregroundStyle(.secondary)
        }
        Button {
            if store.applyReplacement(replacement) {
                failed = false
                chat.markApplied(cardId: card.id, in: messageId)
            } else {
                failed = true
            }
        } label: {
            Label(card.applied ? "Замінено в програмі" : "Замінити в активній програмі",
                  systemImage: card.applied ? "checkmark" : "arrow.triangle.2.circlepath")
                .frame(maxWidth: .infinity)
        }
        .primaryButton()
        .disabled(card.applied)
        if failed {
            Text("Не знайшов цю вправу в активній програмі. Перевірте назву або замініть вручну в редакторі програми.")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private func exerciseMini(_ name: String) -> some View {
        let target = AppStore.normalize(name)
        let match = store.allExercises.first { AppStore.normalize($0.name) == target }
            ?? Exercise(id: "preview", name: name, muscle: MuscleGroup.guess(from: name), equipment: Equipment.guess(from: name))
        return VStack(spacing: 4) {
            ExerciseThumb(exercise: match, width: 96, height: 70)
            Text(name)
                .font(.caption2)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 96)
        }
    }

    static func reps(min: Int, max: Int) -> String {
        min == max ? "\(min)" : "\(min)–\(max)"
    }

    static func reps(_ item: ProposedProgram.Item) -> String {
        item.repsMin == item.repsMax ? "\(item.repsMin)" : "\(item.repsMin)–\(item.repsMax)"
    }
}
