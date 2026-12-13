import AVFoundation
import SwiftUI
import Vision
import VisionKit

/// Add Food's Scan Barcode stage: the camera reads a package's barcode (or
/// it's typed), and it's looked up in the saved foods first, then in the
/// bundled copy of Open Food Facts' Canadian products. Nothing leaves the
/// phone. A find goes to Choose Amount; a product that isn't listed, or is
/// listed without calories and macros, goes to New Entry with the barcode
/// kept, so the next scan finds the food made there.
struct BarcodeScanStage: View {

    enum Outcome {
        /// A saved food with this barcode.
        case saved(Food)
        /// Open Food Facts' product, as a food not saved yet.
        case product(BarcodeDatabase.Product, Food)
        /// Nothing usable: make it in New Entry under this barcode.
        case newEntry(name: String, barcode: String)
    }

    var onOutcome: (Outcome) -> Void

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var settings: GlobalSettings
    @ObservedObject private var database = BarcodeDatabase.shared

    @State private var camera: CameraState = .checking
    /// What the last scan found, shown in the camera's place until Scan Again.
    @State private var result: ScanResult?
    /// Keys read while the list was still loading.
    @State private var pendingKeys: [String]?
    /// A new camera (and a fresh read) for each Scan Again.
    @State private var attempt = 0
    @State private var typed = ""
    @State private var typedProblem: String?
    @FocusState private var isTyping: Bool

    enum CameraState: Equatable {
        case checking, ready, denied, unsupported
        case failed(String)
    }

    enum ScanResult: Equatable {
        case notFound(key: String)
        case noValues(BarcodeDatabase.Product)
        case listFailed(key: String)
    }

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let result {
                    resultCard(result)
                } else if isTyping && camera != .ready {
                    // Typing: the no-camera message was read already, and on
                    // a small phone the keyboard leaves no room for it.
                    Color.clear
                } else {
                    cameraArea
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            typedRow
            footer
        }
        .task { await checkCamera() }
        .onAppear { database.loadIfNeeded() }
        .onChange(of: database.index?.count) { _, _ in resolvePending() }
        .onChange(of: databaseFailure) { _, _ in resolvePending() }
    }

    // MARK: - camera

    @ViewBuilder
    private var cameraArea: some View {
        switch camera {
        case .checking:
            ProgressView()
        case .ready:
            ZStack(alignment: .bottom) {
                BarcodeCameraView(onScan: { payload, symbology in
                    let keys = Barcode.keys(for: payload, symbology: symbology)
                    // Not a product barcode after all: read again.
                    if keys.isEmpty { attempt += 1 } else { lookUp(keys) }
                }, onFailure: { message in
                    camera = .failed(message)
                })
                .id(attempt)
                Text(pendingKeys == nil ? "Point the camera at the barcode" : "Looking it up\u{2026}")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Camera. Point it at a barcode.")
        case .denied:
            MealEmptyState(title: "Forge can\u{2019}t use the camera",
                           message: "Allow camera access for Forge in Settings to scan barcodes, or type the barcode below.",
                           buttonTitle: "Open Settings", buttonSymbol: "gear",
                           action: openSettings) {
                cameraIcon("video.slash.fill")
            }
        case .unsupported:
            MealEmptyState(title: "This device can\u{2019}t scan barcodes",
                           message: "Type the numbers under the bars below instead.") {
                cameraIcon("barcode.viewfinder")
            }
        case .failed(let message):
            MealEmptyState(title: "The camera stopped",
                           message: message + " Type the barcode below, or try again.",
                           buttonTitle: "Try Again", buttonSymbol: "arrow.clockwise",
                           action: { camera = .checking; attempt += 1; Task { await checkCamera() } }) {
                cameraIcon("exclamationmark.triangle.fill")
            }
        }
    }

    private func cameraIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 36))
            .foregroundStyle(MealStyle.tertiary)
    }

    private func checkCamera() async {
        guard DataScannerViewController.isSupported else {
            camera = .unsupported
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                camera = .denied
                return
            }
        default:
            camera = .denied
            return
        }
        camera = DataScannerViewController.isAvailable
            ? .ready : .failed("The camera isn\u{2019}t available right now.")
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    // MARK: - typed

    private var typedRow: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                TextField("", text: $typed, prompt: Text("Or type the barcode").foregroundColor(MealStyle.tertiary))
                    .font(.system(size: 20, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .keyboardType(.numberPad)
                    .focused($isTyping)
                    .accessibilityLabel("Barcode number")
                    .onChange(of: typed) { _, newValue in
                        let digits = String(Barcode.digits(newValue).prefix(14))
                        if digits != newValue { typed = digits }
                        typedProblem = nil
                    }
                Button(action: lookUpTyped) {
                    Text("Look Up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(9)
                        .background(settings.fgColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(typed.isEmpty)
                .opacity(typed.isEmpty ? 0.4 : 1)
            }
            .mealCard(padding: 12, fill: MealStyle.raised)
            if let typedProblem {
                Text(typedProblem)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(MealStyle.offTargetRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func lookUpTyped() {
        if let problem = Barcode.problem(withTyped: typed) {
            typedProblem = problem
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        isTyping = false
        lookUp(Barcode.keys(for: typed, symbology: .unknown))
    }

    // MARK: - the list's state

    private var databaseFailure: String? {
        if case .failed(let message) = database.state { return message }
        return nil
    }

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: 4) {
            switch database.state {
            case .notLoaded, .loading:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading Open Food Facts\u{2019} products\u{2026}")
                }
                .font(.system(size: 13))
                .foregroundStyle(MealStyle.secondary)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(settings.fgColor)
            case .loaded(let index):
                Text("Looks up \(index.count.formatted()) products sold in Canada, from Open Food Facts (\(Self.exportDateText(index.exportDate))), kept on this phone.")
                    .font(.system(size: 12))
                    .foregroundStyle(MealStyle.secondary)
            }
            Text(BarcodeDatabase.attribution)
                .font(.system(size: 11))
                .foregroundStyle(MealStyle.tertiary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    /// "2026-12-12" → "December 12, 2026".
    static func exportDateText(_ date: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let parsed = parser.date(from: date) else { return date }
        let shown = DateFormatter()
        shown.timeZone = TimeZone(identifier: "UTC")
        shown.dateStyle = .long
        return shown.string(from: parsed)
    }

    // MARK: - looking it up

    private func lookUp(_ keys: [String]) {
        guard let first = keys.first else {
            typedProblem = "That isn\u{2019}t a barcode."
            return
        }
        // Saved foods first: a product saved before (maybe edited), or a food
        // made in New Entry after an earlier scan found nothing.
        if let food = mealPlan.food(barcodeKeys: keys) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onOutcome(.saved(food))
            return
        }
        switch database.state {
        case .loaded(let index):
            resolve(keys, in: index)
        case .failed:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            result = .listFailed(key: first)
        case .notLoaded, .loading:
            pendingKeys = keys
        }
    }

    private func resolvePending() {
        guard let keys = pendingKeys else { return }
        switch database.state {
        case .loaded(let index):
            pendingKeys = nil
            resolve(keys, in: index)
        case .failed:
            pendingKeys = nil
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            result = .listFailed(key: keys[0])
        case .notLoaded, .loading:
            break
        }
    }

    private func resolve(_ keys: [String], in index: BarcodeDatabase.Index) {
        guard let product = index.product(forKeys: keys) else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            result = .notFound(key: keys[0])
            return
        }
        guard let food = BarcodeDatabase.food(from: product) else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            result = .noValues(product)
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onOutcome(.product(product, food))
    }

    private func scanAgain() {
        result = nil
        typed = ""
        typedProblem = nil
        attempt += 1
    }

    // MARK: - results

    @ViewBuilder
    private func resultCard(_ result: ScanResult) -> some View {
        switch result {
        case .notFound(let key):
            resultLayout(title: "Not in Open Food Facts",
                         detail: "Barcode \(Barcode.display(key))",
                         message: "Forge\u{2019}s copy of Open Food Facts\u{2019} Canadian products doesn\u{2019}t have it. Make it in New Entry from the label, and scanning it again will find it.",
                         newEntryName: "", key: key)
        case .noValues(let product):
            resultLayout(title: product.displayName.isEmpty ? "No calories or macros" : product.displayName,
                         detail: "Barcode \(Barcode.display(product.code))",
                         message: "Open Food Facts lists it, but not all of its calories, protein, carbs and fat. Copy them from the label in New Entry, and scanning it again will find it.",
                         newEntryName: product.displayName, key: product.code)
        case .listFailed(let key):
            resultLayout(title: "Couldn\u{2019}t look it up",
                         detail: "Barcode \(Barcode.display(key))",
                         message: (databaseFailure ?? "Open Food Facts\u{2019} product list couldn\u{2019}t be read.")
                            + " You can still make it in New Entry.",
                         newEntryName: "", key: key)
        }
    }

    @ViewBuilder
    private func resultButtons(newEntryName: String, key: String) -> some View {
        Button(action: scanAgain) {
            Label("Scan Again", systemImage: "barcode.viewfinder")
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .foregroundStyle(settings.fgColor)
                .padding(14)
                .background(MealStyle.track, in: Capsule())
        }
        .buttonStyle(.plain)
        Button { onOutcome(.newEntry(name: newEntryName, barcode: key)) } label: {
            Label("New Entry", systemImage: "plus")
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .foregroundStyle(.black)
                .padding(14)
                .background(settings.fgColor, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func resultLayout(title: String, detail: String, message: String, newEntryName: String,
                              key: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "barcode")
                .font(.system(size: 36))
                .foregroundStyle(MealStyle.tertiary)
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(MealStyle.titleGrey)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(MealStyle.secondary)
                .frame(maxWidth: 340)
            // Side by side when they fit on one line each, else stacked.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { resultButtons(newEntryName: newEntryName, key: key) }
                VStack(spacing: 12) { resultButtons(newEntryName: newEntryName, key: key) }
            }
            .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .mealCard(padding: 0, fill: MealStyle.raised)
    }
}

// MARK: - the camera

/// VisionKit's live barcode reader (`DataScannerViewController`), which needs
/// a real device with a camera. It reports the first barcode it reads, once;
/// a new view (`.id`) reads again.
struct BarcodeCameraView: UIViewControllerRepresentable {
    var onScan: (String, Barcode.Symbology) -> Void
    var onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> ScannerHost {
        let host = ScannerHost()
        host.scanner.delegate = context.coordinator
        host.onStartFailure = { message in context.coordinator.parent.onFailure(message) }
        return host
    }

    func updateUIViewController(_ host: ScannerHost, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIViewController(_ host: ScannerHost, coordinator: Coordinator) {
        host.scanner.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: BarcodeCameraView
        private var delivered = false

        init(_ parent: BarcodeCameraView) { self.parent = parent }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !delivered else { return }
            for item in addedItems {
                guard case .barcode(let barcode) = item, let payload = barcode.payloadStringValue else { continue }
                delivered = true
                dataScanner.stopScanning()
                let symbology: Barcode.Symbology
                switch barcode.observation.symbology {
                case .ean13: symbology = .ean13
                case .ean8: symbology = .ean8
                case .upce: symbology = .upce
                default: symbology = .unknown
                }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                parent.onScan(payload, symbology)
                return
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            parent.onFailure(ScannerHost.describe(error))
        }
    }
}

/// Holds the scanner as a child and starts it once it is on screen (starting
/// it earlier doesn't reliably show the camera).
final class ScannerHost: UIViewController {
    let scanner = DataScannerViewController(
        recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
        qualityLevel: .balanced,
        recognizesMultipleItems: false,
        isHighFrameRateTrackingEnabled: false,
        isPinchToZoomEnabled: true,
        isGuidanceEnabled: true,
        isHighlightingEnabled: true)
    var onStartFailure: ((String) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            Log.debug("[BarcodeScan] startScanning failed: \(error)")
            onStartFailure?(Self.describe(error))
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        scanner.stopScanning()
    }

    static func describe(_ error: Error) -> String {
        guard let unavailable = error as? DataScannerViewController.ScanningUnavailable else {
            return "The camera couldn\u{2019}t start (\(error.localizedDescription))."
        }
        switch unavailable {
        case .unsupported: return "This device can\u{2019}t scan barcodes."
        case .cameraRestricted: return "Camera access is restricted on this phone."
        @unknown default: return "The camera couldn\u{2019}t start."
        }
    }
}
