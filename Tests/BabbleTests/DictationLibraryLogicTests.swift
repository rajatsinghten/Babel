// SPDX-License-Identifier: MIT

import BabbleCore
import Testing

struct DictationLibraryLogicTests {
    @Test func `vocabulary trims blanks, removes null bytes, and deduplicates case-insensitively`() {
        let raw = "  OpenAI \r\n\nopenai\nbad\0entry\n  Babble  \nBABBLE\n"
        #expect(DictationLibraryLogic.vocabulary(from: raw) == ["OpenAI", "Babble"])
    }

    @Test func `expandSnippets handles longest-first, urls with equals, boundaries, and non-recursion`() {
        let snippets = """
            my email = me@example.com
            my email work = work@example.com
            docs = https://example.com?a=1&b=2
            foo = bar
            bar = baz
            """
        let result = DictationLibraryLogic.expandSnippets(
            in: "Send my email work and my email, plus docs and foo! (my emailer)",
            using: snippets
        )
        #expect(result == "Send work@example.com and me@example.com, plus https://example.com?a=1&b=2 and bar! (my emailer)")
    }

    @Test func `expandSnippets handles unicode normalization and emoji offsets`() {
        let snippets = "caf\u{00E9} = coffee shop"
        let input = "😀 Meet at Caf\u{0065}\u{0301} tomorrow!"
        #expect(DictationLibraryLogic.expandSnippets(in: input, using: snippets) == "😀 Meet at coffee shop tomorrow!")
    }

    @Test func `isTerminalBundleID identifies supported terminals only`() {
        #expect(DictationLibraryLogic.isTerminalBundleID("com.apple.Terminal"))
        #expect(DictationLibraryLogic.isTerminalBundleID("com.mitchellh.ghostty"))
        #expect(!DictationLibraryLogic.isTerminalBundleID("com.openai.codex"))
        #expect(!DictationLibraryLogic.isTerminalBundleID(nil))
    }
}
