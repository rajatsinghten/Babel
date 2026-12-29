// SPDX-License-Identifier: MIT

import BabbleCore
import Combine
import Foundation

@MainActor
final class SpeechToTextService: ObservableObject {
    static let shared = SpeechToTextService()

    enum State: Equatable {
        case idle, preparingSpeech, requestingPermission, listening, finishing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var latestTranscript = ""
    @Published private(set) var formattingMode = FormattingMode.current()

    private let hotkey = QuickToolHotkey(id: 19)
    private var recording: AppleDictation?
    private var operation: Task<Void, Never>?
    private var timer: Timer?
    private var generation = UUID()
    private var held = false
    private var recordingStartedWithShortcut = false
    private var recordingStarted = ContinuousClock.now
    private var target: DictationTarget?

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

    var canCancel: Bool {
        switch state {
        case .preparingSpeech, .requestingPermission, .listening: true
        default: false
        }
    }

    var statusMessage: String? {
        switch state {
        case .idle: nil
        case .preparingSpeech: "Preparing Apple speech recognition…"
        case .requestingPermission: "Waiting for microphone permission…"
        case .listening: "Listening…"
        case .finishing: "Transcribing…"
        case .failed(let message): message
        }
    }

    func syncWithPreferences() {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.speechToTextShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.speechToTextShortcut, fallback: .speechToTextDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut)
    }

    func setFormattingMode(_ mode: FormattingMode) {
        guard !isBusy, mode == .off || SmartFormatting.unavailableMessage == nil else { return }
        formattingMode = mode
        mode.save()
    }

    func start(pushToTalk: Bool = false) {
        guard !isBusy else { return }
        recordingStartedWithShortcut = pushToTalk
        target = DictationTarget()
        let vocabulary = DictationLibrary.shared.vocabulary
        let id = UUID()
        generation = id
        state = .requestingPermission

        operation = Task { [self] in
            let granted = await withCheckedContinuation { continuation in
                Permissions.shared.requestMicrophone { continuation.resume(returning: $0) }
            }
            guard generation == id else { return }
            guard granted else {
                fail("Allow Microphone access in System Settings to dictate.")
                return
            }
            guard !pushToTalk || held else {
                reset()
                return
            }

            state = .preparingSpeech
            QuickToolHUD.showListening(message: "Preparing Apple speech recognition…")
            do {
                let active = try await AppleDictation.start(locale: .current, vocabulary: vocabulary) {
                    self.generation == id && (!pushToTalk || self.held)
                }
                guard generation == id else {
                    active.cancel()
                    return
                }
                recording = active
                operation = nil
                recordingStarted = .now
                state = .listening
                QuickToolHUD.showListening(message: "Listening…")
                let timer = Timer(timeInterval: active.maximumDuration, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.generation == id else { return }
                        self.finish()
                    }
                }
                self.timer = timer
                RunLoop.main.add(timer, forMode: .common)
            } catch is CancellationError {
                guard generation == id else { return }
                reset()
            } catch {
                guard generation == id else { return }
                fail(error.localizedDescription)
            }
        }
    }

    func finish() {
        guard state == .listening, let recording else { return }
        timer?.invalidate()
        timer = nil
        guard recordingStarted.duration(to: .now) >= .milliseconds(300) else {
            reset()
            return
        }

        state = .finishing
        QuickToolHUD.showListening(message: "Transcribing…")
        let id = generation
        let isTerminal = target?.isTerminal == true
        let mode = formattingMode
        let vocabulary = DictationLibrary.shared.vocabulary
        let shouldFormat = switch mode {
        case .off: false
        case .exactPunctuation: target != nil && !isTerminal
        case .smartEdit: true
        }
        operation = Task {
            do {
                let raw = try await recording.finish()
                guard generation == id else { return }
                self.recording = nil
                if shouldFormat, !raw.isEmpty, SmartFormatting.unavailableMessage == nil {
                    QuickToolHUD.showListening(message: mode == .smartEdit ? "Editing…" : "Formatting…")
                }
                let text = shouldFormat
                    ? await SmartFormatting.format(raw, mode: mode, isTerminal: isTerminal, vocabulary: vocabulary)
                    : raw
                guard generation == id else { return }
                operation = nil
                deliver(text, operation: id)
            } catch is CancellationError {
                guard generation == id else { return }
                reset()
            } catch {
                guard generation == id else { return }
                fail(error.localizedDescription)
            }
        }
    }

    func cancel() {
        if canCancel { reset() }
    }

    func suspend() {
        hotkey.unregister()
        reset()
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
        operation?.cancel()
        operation = nil
        timer?.invalidate()
        timer = nil
        recording?.cancel()
        recording = nil
        target = nil
        QuickToolHUD.hideListening()
        state = .idle
    }

    private func fail(_ message: String) {
        reset()
        state = .failed(message)
        QuickToolHUD.showListening(message: message)
        let id = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.generation == id else { return }
            QuickToolHUD.hideListening()
            if case .failed = self.state {
                self.state = .idle
            }
        }
    }
}
