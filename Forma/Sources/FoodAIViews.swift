import AVFoundation
import PhotosUI
import SwiftUI

// MARK: - Оцінка їжі за фото чи описом

struct FoodAIView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    let day: String
    @Binding var meal: Meal
    var onAdded: () -> Void
    var onProductFound: (FoodItem) -> Void

    struct EditableFood: Identifiable {
        let id = UUID()
        var include = true
        var name: String
        var grams: Double
        var per100: Nutrients
    }

    @State var image: UIImage? = nil
    @State var imageJPEG: Data? = nil
    @State var photoItem: PhotosPickerItem? = nil
    @State var showCamera = false
    @State var note = ""
    @State var isAnalyzing = false
    @State var errorText: String? = nil
    @State var barcodeInfo: String? = nil
    @State var analysis: FoodAnalysis? = nil
    @State var items: [EditableFood] = []

    private var total: Nutrients {
        items.filter(\.include).reduce(Nutrients.zero) { $0 + $1.per100.scaled($1.grams / 100) }
    }

    var body: some View {
        Form {
            photoSection
            Section {
                TextField("Опис або уточнення (необов'язково)", text: $note, axis: .vertical)
                    .lineLimit(2...5)
            } footer: {
                Text("Напр.: «гречка з куркою, порція ~300 г» або «2 яйця, тост з маслом, кава з молоком». Можна без фото — лише текстом.")
            }
            Section {
                Button {
                    hideKeyboard()
                    Task { await analyze() }
                } label: {
                    HStack {
                        Spacer()
                        if isAnalyzing {
                            ProgressView().padding(.trailing, 6)
                        } else {
                            Image(systemName: "sparkles").symbolEffect(.pulse, isActive: image != nil || !note.trimmed.isEmpty)
                        }
                        Text(isAnalyzing ? "Аналізую…" : "Оцінити КБЖУ").bold()
                        Spacer()
                    }
                }
                .disabled(isAnalyzing || (image == nil && note.trimmed.isEmpty))
                if !router.hasAIKey {
                    Text("Для оцінки потрібен API-ключ Claude — додайте його у вкладці «Профіль».")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if let barcodeInfo {
                    Text(barcodeInfo).font(.footnote).foregroundStyle(.secondary)
                }
                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(.red)
                }
            }
            if let analysis, !items.isEmpty {
                resultSections(analysis)
            }
        }
        .navigationTitle("Фото та ШІ")
        .navigationBarTitleDisplayMode(.inline)
        .appBackground()
        .animation(.snappy, value: items.count)
        .animation(.snappy, value: image != nil)
        .sensoryFeedback(.success, trigger: items.count) { old, new in old == 0 && new > 0 }
        .keyboardDoneButton()
        .onChange(of: photoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self), let picked = UIImage(data: data) {
                    await setImage(picked)
                }
                photoItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { picked in
                Task { await setImage(picked) }
            }
            .ignoresSafeArea()
        }
    }

    private var photoSection: some View {
        Section {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 260)
                    .overlay {
                        if isAnalyzing { ScanningOverlay() }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
            HStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("Камера", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Галерея", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                if image != nil {
                    Button(role: .destructive) {
                        image = nil
                        imageJPEG = nil
                        barcodeInfo = nil
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }
        } header: {
            Text("Фото страви, продукту або етикетки")
        } footer: {
            Text("Якщо на фото є штрихкод — товар знайдеться в базі. Етикетку з харчовою цінністю ШІ прочитає.")
        }
    }

    @ViewBuilder
    private func resultSections(_ analysis: FoodAnalysis) -> some View {
        Section {
            ForEach($items) { $item in
                EditableFoodRow(item: $item)
            }
        } header: {
            Text("\(analysis.dishName) · \(analysis.confidenceTitle)")
        } footer: {
            if !analysis.notes.isEmpty { Text(analysis.notes) }
        }
        if let rating = analysis.rating {
            Section {
                FoodRatingCard(rating: rating)
            }
        }
        Section("Разом") {
            NutrientsSummary(nutrients: total)
            Picker("Прийом їжі", selection: $meal) {
                ForEach(Meal.allCases) { Text($0.title).tag($0) }
            }
        }
        Section {
            Button {
                for item in items where item.include && item.grams > 0 {
                    store.addEntry(DiaryEntry(day: day, meal: meal, name: item.name, grams: item.grams, per100: item.per100,
                                              rating: analysis.rating))
                }
                onAdded()
            } label: {
                Text("Додати в щоденник").bold().frame(maxWidth: .infinity)
            }
            .disabled(!items.contains(where: { $0.include && $0.grams > 0 }))
        }
    }

    private func setImage(_ picked: UIImage) async {
        let prepared = ImageTools.prepare(picked)
        image = prepared
        imageJPEG = prepared.jpegData(compressionQuality: 0.8)
        analysis = nil
        items = []
        errorText = nil
        barcodeInfo = nil

        guard let code = await ImageTools.detectBarcode(in: prepared) else { return }
        barcodeInfo = "Знайдено штрихкод \(code), шукаю товар…"
        if let local = store.data.customFoods.first(where: { $0.barcode == code }) {
            onProductFound(local)
            return
        }
        if let product = try? await OpenFoodFacts.product(barcode: code) {
            onProductFound(product)
            return
        }
        barcodeInfo = "Штрихкод \(code) не знайдено в базі — можна оцінити товар за фото за допомогою ШІ."
    }

    private func analyze() async {
        errorText = nil
        isAnalyzing = true
        defer { isAnalyzing = false }
        do {
            let result = try await Claude.analyzeFood(imageJPEG: imageJPEG, description: note)
            analysis = result
            items = result.items.map { EditableFood(name: $0.name, grams: $0.grams, per100: $0.per100) }
            if items.isEmpty {
                errorText = result.notes.isEmpty ? "Не вдалося розпізнати їжу." : result.notes
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct EditableFoodRow: View {
    @Binding var item: FoodAIView.EditableFood

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    item.include.toggle()
                } label: {
                    Image(systemName: item.include ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(item.include ? Color.green : Color.secondary)
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                TextField("Назва", text: $item.name)
                    .font(.body.weight(.medium))
            }
            HStack {
                DecimalField(placeholder: "0", value: $item.grams)
                    .frame(width: 70)
                    .padding(6)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                Text("г").foregroundStyle(.secondary)
                Spacer()
                Text(item.per100.scaled(item.grams / 100).line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .opacity(item.include ? 1 : 0.5)
    }
}

// MARK: - Сканер штрихкодів

struct BarcodeScannerScreen: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            BarcodeScannerView(onCode: onCode)
                .ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 32))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.white)
                    }
                    .padding()
                }
                Spacer()
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.9), lineWidth: 3)
                    .frame(width: 280, height: 160)
                Spacer()
                Text("Наведіть камеру на штрихкод товару")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(Color.black.opacity(0.5), in: Capsule())
                    .padding(.bottom, 40)
            }
        }
        .background(Color.black)
    }
}

struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didFind = false
    private var isConfigured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor [weak self] in
                    if granted { self?.configure(); self?.start() } else { self?.showMessage() }
                }
            }
        default:
            showMessage()
        }
    }

    private func configure() {
        guard !isConfigured,
              let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            if !isConfigured { showMessage() }
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        let wanted: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce, .code128]
        output.metadataObjectTypes = wanted.filter { output.availableMetadataObjectTypes.contains($0) }

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        previewLayer = layer
        isConfigured = true
    }

    private func showMessage() {
        let label = UILabel()
        label.text = "Немає доступу до камери.\nДозвольте його в Параметрах → Forma."
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24)
        ])
    }

    private func start() {
        guard isConfigured, !session.isRunning else { return }
        let captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            captureSession.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning {
            let captureSession = session
            DispatchQueue.global(qos: .userInitiated).async {
                captureSession.stopRunning()
            }
        }
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput,
                                    didOutput metadataObjects: [AVMetadataObject],
                                    from connection: AVCaptureConnection) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let code = object.stringValue else { return }
        Task { @MainActor [weak self] in
            self?.handle(code)
        }
    }

    private func handle(_ code: String) {
        guard !didFind else { return }
        didFind = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCode?(code)
    }
}
