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
        "Як змінити мою програму тренувань, щоб прогресувати?",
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
                            }
                            if chat.isSending {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Помічник думає…").foregroundStyle(.secondary)
                                }
                                .id("typing")
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear { scrollToBottom(proxy, animated: false) }
                    .onChange(of: chat.messages.count) { _, _ in scrollToBottom(proxy, animated: true) }
                    .onChange(of: chat.isSending) { _, _ in scrollToBottom(proxy, animated: true) }
                }
                inputBar
            }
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
            Label("Ваш помічник з харчування й тренувань", systemImage: "sparkles")
                .font(.headline)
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
                        .padding(10)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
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
                    Image(systemName: "camera").font(.title3)
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo").font(.title3)
                }
                TextField("Запитайте про їжу чи тренування…", text: $input, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                Button {
                    send(text: nil)
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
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

    private var bubbleColor: Color {
        if isUser { return Color.accentColor }
        return message.isError ? Color.red.opacity(0.15) : Color(.secondarySystemBackground)
    }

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
                Text(markdown(message.text))
                    .textSelection(.enabled)
                    .padding(12)
                    .foregroundStyle(isUser ? Color.white : Color.primary)
                    .background(bubbleColor, in: RoundedRectangle(cornerRadius: 16))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let program = card.program {
                programContent(program)
            }
            if let food = card.food {
                foodContent(food)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor.opacity(0.5)))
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
        .buttonStyle(.borderedProminent)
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
        .buttonStyle(.borderedProminent)
        .disabled(card.applied)
    }

    static func reps(_ item: ProposedProgram.Item) -> String {
        item.repsMin == item.repsMax ? "\(item.repsMin)" : "\(item.repsMin)–\(item.repsMax)"
    }
}
