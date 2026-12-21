// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI

final class DictationLibrary: ObservableObject {
    static let shared = DictationLibrary()

    enum Section: String, CaseIterable {
        case dictionary = "Dictionary", snippets = "Snippets", history = "History"
    }
    @Published var section = Section.dictionary

    struct Entry: Codable, Identifiable {
        var id = UUID()
        let date: Date
        let text: String
    }

    @Published var words: String {
        didSet { defaults.set(words, forKey: "preferredVocabulary") }
    }
    @Published var snippets: String {
        didSet { defaults.set(snippets, forKey: "spokenSnippets") }
    }
    @Published var savesHistory: Bool {
        didSet { defaults.set(savesHistory, forKey: "savesDictationHistory") }
    }
    @Published private(set) var history: [Entry]

    private let defaults = UserDefaults.standard

    private init() {
        let defaults = UserDefaults.standard
        words = defaults.string(forKey: "preferredVocabulary") ?? ""
        snippets = defaults.string(forKey: "spokenSnippets") ?? ""
        savesHistory = defaults.bool(forKey: "savesDictationHistory")
        history = defaults.data(forKey: "dictationHistory")
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    var vocabulary: [String] {
        var seen: Set<String> = []
        return words.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("\0") && seen.insert($0.lowercased()).inserted }
    }

    func expandSnippets(in text: String) -> String {
        var expansions: [String: String] = [:]
        for line in snippets.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, !pair[0].isEmpty, !pair[1].isEmpty {
                expansions[pair[0].lowercased()] = pair[1]
            }
        }

        let phrases = expansions.keys.sorted {
            $0.count == $1.count ? $0 < $1 : $0.count > $1.count
        }.map(NSRegularExpression.escapedPattern(for:))
        guard !phrases.isEmpty,
              let pattern = try? NSRegularExpression(
                  pattern: "(?<![\\p{L}\\p{N}_])(?:\(phrases.joined(separator: "|")))(?![\\p{L}\\p{N}_])",
                  options: [.caseInsensitive]
              ) else { return text }

        let expanded = NSMutableString(string: text)
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: text),
                  let replacement = expansions[text[range].lowercased()] else { continue }
            expanded.replaceCharacters(in: match.range, with: replacement)
        }
        return expanded as String
    }

    func remember(_ text: String) {
        guard savesHistory else { return }
        history.insert(Entry(date: Date(), text: text), at: 0)
        history = Array(history.prefix(50))
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: "dictationHistory") }
    }

    func clearHistory() {
        history = []
        defaults.removeObject(forKey: "dictationHistory")
    }
}

struct DictationLibraryView: View {
    @ObservedObject var library: DictationLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Dictation library").babbleHeading()
            Picker("Section", selection: $library.section) {
                ForEach(DictationLibrary.Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            switch library.section {
            case .dictionary:
                editor("Add names or phrases to recognize, one per line.", text: $library.words)
            case .snippets:
                editor("Use one shortcut per line, like my email = me@example.com.", text: $library.snippets)
            case .history:
                history
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 32)
        .padding(.top, 12)
        .padding(.bottom, 32)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 380, idealHeight: 430)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Keep the last 50 transcripts on this Mac", isOn: $library.savesHistory)
                .toggleStyle(.switch)
            if library.history.isEmpty {
                ContentUnavailableView("No transcripts", systemImage: "clock")
            } else {
                List(library.history) { entry in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.date, format: .dateTime.month().day().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(entry.text).textSelection(.enabled)
                        }
                        Spacer(minLength: 12)
                        Button("Copy") { TranscriptCopyPanel.copy(entry.text) }
                            .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 6)
                }
                .scrollContentBackground(.hidden)
                Button("Clear History…", role: .destructive, action: confirmClear)
            }
        }
    }

    private func confirmClear() {
        let alert = NSAlert()
        alert.messageText = "Clear all saved transcripts?"
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Clear History").hasDestructiveAction = true
        if alert.runModal() == .alertSecondButtonReturn { library.clearHistory() }
    }

    private func editor(_ instruction: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(instruction).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .accessibilityLabel(instruction)
                .babbleSurface()
        }
    }
}

enum TranscriptCopyPanel {
    private static var window: NSWindow?

    static func show(_ text: String) {
        let content = VStack(alignment: .leading, spacing: 16) {
            Text("Your transcript").babbleHeading()
            ScrollView {
                Text(text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .babbleSurface()
            HStack {
                Spacer()
                Button("Close") { window?.close() }
                    .keyboardShortcut(.cancelAction)
                Button("Copy Transcript") {
                    copy(text)
                    window?.close()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 32)
        .padding(.bottom, 28)
        .padding(.top, 12)
        .frame(width: 480, height: 280)
        let panel = window ?? NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        panel.styleForBabble("Babble Transcript")
        panel.contentViewController = NSHostingController(rootView: content)
        panel.center()
        window = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
