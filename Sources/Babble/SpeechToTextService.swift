// SPDX-License-Identifier: MIT

import AppKit
import Combine

final class SpeechToTextService: ObservableObject {
    static let shared = SpeechToTextService()

    enum State: Equatable {
        case idle, downloading, loading, requestingPermission, listening, finishing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var latestTranscript = ""

    @Published private(set) var formattingEnabled = UserDefaults.standard.bool(forKey: "smartFormatting")

    private let formatter = SmartFormatting()
    private let hotkey = QuickToolHotkey(id: 19)
    private let inference = DispatchQueue(label: "com.babble.inference", qos: .userInitiated)
    private var engine: Parakeet? // Accessed only on the inference queue.
    private var pieces = DictationPieces() // Accessed only on the inference queue.
    private var capture: MicrophoneCapture?
    private var downloadingModel: SpeechModel = .recognition
    private var download: Task<Void, Never>?
    private var timer: Timer?
    private var generation = UUID()
    private var held = false
    private var recordingStartedWithShortcut = false
    private var processing = false
    private var recordingStarted = ContinuousClock.now
    private var target: DictationTarget?
    private var vocabulary: [String] = []

    private init() {
        hotkey.onPress = { [weak self] in
            self?.held = true
            self?.start(pushToTalk: true)
        }
        hotkey.onRelease = { [weak self] in
            self?.held = false
            if self?.recordingStartedWithShortcut == true { self?.finish() }
        }
    }

    var isBusy: Bool {
        switch state {
        case .idle, .failed: false
        default: true
        }
    }

    var statusMessage: String? {
        switch state {
        case .idle: SpeechModel.recognition.isInstalled ? nil : "Download the English speech model (539 MB)."
        case .downloading:
            progress >= 1 ? "Verifying model…" :
                "Downloading \(downloadingModel == .recognition ? "speech" : "formatting") model… \(Int(progress * 100))%"
        case .loading: "Loading Parakeet…"
        case .requestingPermission: "Waiting for microphone permission…"
        case .listening: "Listening…"
        case .finishing: "Transcribing…"
        case .failed(let message): message
        }
    }

    func syncWithPreferences() {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.speechToTextShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.speechToTextShortcut, fallback: .speechToTextDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut,
                                                  storageKey: DefaultsKey.speechToTextShortcut)
    }

    func prepare() {
        guard !isBusy else { return }
        if formattingEnabled, SpeechModel.cleanup.isInstalled { formatter.prepare() }
        if SpeechModel.recognition.isInstalled { warmModel() }
    }

    func toggleFormatting() {
        guard !isBusy else { return }
        if formattingEnabled {
            setFormatting(false)
        } else if SpeechModel.cleanup.isInstalled {
            setFormatting(true)
        } else {
            downloadModel(.cleanup)
        }
    }

    private func setFormatting(_ enabled: Bool) {
        formattingEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "smartFormatting")
        if enabled { formatter.prepare() } else { formatter.stop() }
    }

    func downloadModel(_ model: SpeechModel = .recognition) {
        guard !isBusy, !model.isInstalled else { return }
        downloadingModel = model
        let operation = UUID()
        generation = operation
        progress = 0
        state = .downloading
        download = Task { @MainActor [weak self] in
            do {
                try await model.download { fraction in
                    DispatchQueue.main.async {
                        let service = SpeechToTextService.shared
                        guard service.generation == operation else { return }
                        service.progress = fraction
                    }
                }
                guard let self, self.generation == operation else { return }
                self.download = nil
                if model == .recognition {
                    self.warmModel()
                } else {
                    self.setFormatting(true)
                    self.state = .idle
                }
            } catch {
                guard let self, self.generation == operation else { return }
                self.download = nil
                self.fail(error.localizedDescription)
            }
        }
    }

    func start(pushToTalk: Bool = false) {
        guard !isBusy else { return }
        guard SpeechModel.recognition.isInstalled else {
            downloadModel()
            return
        }
        if formattingEnabled { formatter.prepare() }
        recordingStartedWithShortcut = pushToTalk
        target = DictationTarget()
        vocabulary = DictationLibrary.shared.vocabulary
        let operation = UUID()
        generation = operation
        state = .requestingPermission
        Permissions.shared.requestMicrophone { [weak self] granted in
            guard let self, self.generation == operation else { return }
            guard granted else {
                self.fail("Allow Microphone access in System Settings to dictate.")
                return
            }
            guard !pushToTalk || self.held else {
                self.state = .idle
                return
            }
            self.beginRecording()
        }
    }

    func finish() {
        guard state == .listening, let capture else { return }
        timer?.invalidate()
        timer = nil
        self.capture = nil
        let tail = capture.stop()
        if recordingStarted.duration(to: .now) < .milliseconds(500) {
            reset()
            return
        }
        state = .finishing
        QuickToolHUD.showListening(message: "Transcribing…")
        let operation = generation
        let vocabulary = self.vocabulary
        let smartFormatting = formattingEnabled && target?.isSuitableForFormatting == true
        inference.async {
            let result = Result {
                defer { self.pieces = DictationPieces() }
                self.pieces.append(try tail.get())
                let text = try self.pieces.finish(using: self.loadedEngine(), vocabulary: vocabulary)
                return smartFormatting ? self.formatter.format(text) : text
            }
            DispatchQueue.main.async {
                guard self.generation == operation else { return }
                switch result {
                case .success(let text): self.deliver(text, operation: operation)
                case .failure(let error): self.fail(error.localizedDescription)
                }
            }
        }
    }

    func cancel() {
        switch state {
        case .listening, .requestingPermission, .downloading:
            reset()
        default:
            break
        }
    }

    func suspend() {
        hotkey.unregister()
        reset()
        formatter.stop()
    }

    private func beginRecording() {
        let capture = MicrophoneCapture()
        do {
            try capture.start()
        } catch {
            fail(error.localizedDescription)
            return
        }
        self.capture = capture
        recordingStarted = .now
        processing = false
        inference.async { self.pieces = DictationPieces() }
        state = .listening
        QuickToolHUD.showListening(message: "Listening…")
        let operation = generation
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.generation == operation, self.state == .listening else { return }
            if self.recordingStarted.duration(to: .now) >= .seconds(300) {
                self.finish()
            } else {
                self.advance(operation: operation)
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func advance(operation: UUID) {
        guard !processing, let capture else { return }
        let samples: [Float]
        do {
            samples = try capture.drain()
        } catch {
            fail(error.localizedDescription)
            return
        }
        guard !samples.isEmpty else { return }
        processing = true
        let vocabulary = self.vocabulary
        inference.async {
            self.pieces.append(samples)
            // A failed piece remains buffered and is retried on the next pass.
            if let engine = try? self.loadedEngine() {
                try? self.pieces.advance(using: engine, vocabulary: vocabulary)
            }
            DispatchQueue.main.async {
                guard self.generation == operation else { return }
                self.processing = false
            }
        }
    }

    private func warmModel() {
        state = .loading
        let operation = generation
        inference.async {
            let result = Result { _ = try self.loadedEngine() }
            DispatchQueue.main.async {
                guard self.generation == operation else { return }
                switch result {
                case .success: self.state = .idle
                case .failure(let error): self.fail(error.localizedDescription)
                }
            }
        }
    }

    private func loadedEngine() throws -> Parakeet {
        if let engine { return engine }
        let engine = try Parakeet(url: SpeechModel.recognition.file)
        self.engine = engine
        return engine
    }

    private func deliver(_ raw: String, operation: UUID) {
        let text = DictationLibrary.shared.expandSnippets(in: raw)
        QuickToolHUD.hideListening()
        guard !text.isEmpty else {
            state = .idle
            return
        }
        latestTranscript = text
        DictationLibrary.shared.remember(text)

        let fallback = { [weak self] in
            guard let self, self.generation == operation else { return }
            self.state = .idle
            TranscriptCopyPanel.show(text)
        }
        guard let target, target.canPaste else {
            fallback()
            return
        }
        if !TransientPaste.shared.paste(text, target: target, didPostShortcut: { [weak self] in
            guard let self, self.generation == operation else { return }
            self.state = .idle
        }, didFail: fallback) {
            fallback()
        }
    }

    private func reset() {
        generation = UUID()
        held = false
        download?.cancel()
        download = nil
        timer?.invalidate()
        timer = nil
        _ = capture?.stop()
        capture = nil
        processing = false
        inference.async { self.pieces = DictationPieces() }
        QuickToolHUD.hideListening()
        state = .idle
    }

    private func fail(_ message: String) {
        reset()
        state = .failed(message)
        QuickToolHUD.showListening(message: message)
        let operation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard self?.generation == operation else { return }
            QuickToolHUD.hideListening()
        }
    }
}
