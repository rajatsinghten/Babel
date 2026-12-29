<p align="center">
  <img src="Babble.png" width="144" alt="White radio-wave icon on a navy tile">
</p>

<h1 align="center">Babble</h1>

<p align="center">Babble is an on-device dictation app for the macOS menu bar (from the <a href="https://github.com/rajatsinghten/Babel">Babel</a> repository).</p>

Hold a shortcut, speak, and release to insert text into the app you’re using. Babble requires an Apple Silicon Mac running macOS 14 Sonoma or later.

## Get started

1. Download [Babble.dmg](https://github.com/rajatsinghten/Babel/releases/latest/download/Babble.dmg), open it, and drag **Babble** into **Applications**. Builds are ad-hoc signed rather than notarized, so approve it on first launch if macOS prompts.
2. Open Babble and allow **Microphone** access. On a Mac using the legacy recognizer, also allow **Speech Recognition** when prompted.
3. For automatic paste, open **Permissions & Paste Test…**. Use **System & App Protection Override** on macOS 27.3 and later (choosing the apps where Babble can paste), or **Accessibility** on earlier releases. **Test Paste in TextEdit** confirms whether text reaches a separate app.
4. Hold **⇧⌘R**, speak, and release (minimum hold 300 ms). You can change the shortcut, start and stop dictation, or toggle **Show in Menu Bar** from the menu. If you hide the icon, reopen Babble to restore it.

## Speech and formatting

- **Dictation** uses Apple’s on-device Speech framework and the Mac’s current locale. On macOS 26 and later, Babble uses `SpeechAnalyzer` (up to 5 minutes per recording) when it supports the locale. macOS may download Apple-managed speech assets on first use; hold the shortcut again once setup finishes if you released it while waiting. Earlier releases and unsupported locales use Apple’s legacy on-device recognizer, capped at 50 seconds.
- **Smart Formatting** uses the on-device Apple Intelligence model on supported Macs with macOS 26 or later (defaults to **Off** on fresh installs). Enable Apple Intelligence in System Settings, then choose a mode under **Smart Formatting** in Babble’s menu:
  - **Off** keeps Apple Speech’s raw transcript.
  - **Exact Punctuation** fixes capitalization, punctuation, quotation marks, and list layout while preserving every spoken word in the same order. Skips terminal apps, unfocused targets, transcripts over 1,200 characters, or edits taking longer than 4 seconds.
  - **Smart Edit** works as an on-device editor: it strips filler words, resolves mid-sentence self-corrections, formats lists, numbered steps, emails, and technical notes (`authController.js`, `` `null` ``), and handles up to 2,400 characters (10-second timeout). In Terminal, iTerm2, Warp, Ghostty, Alacritty, Kitty, and WezTerm, it runs a lighter plain-text cleanup (up to 1,200 characters, 5-second timeout, no Markdown or backticks).
  - If the model is unavailable, times out, hits a refusal/length/code-fence guardrail (or word-order check in **Exact Punctuation**), Babble falls back to the raw transcript.
- **Dictionary and snippets** are editable in **Dictation Library…**. Add names for Apple Speech to prioritize, or expand spoken phrases into text after dictation. Snippet expansion runs after formatting in all modes (including **Off**).
- **Automatic paste and fallback.** Babble restores the clipboard when possible and opens a copy window if paste is blocked. For Chromium/Electron apps that return `kAXErrorNoValue` (`-25212`) for the focused element, Babble attempts `AXManualAccessibility` and falls back to confirming the same focused window stayed active (secure-field checks run whenever an element is exposed). Opt in to store up to 50 transcripts locally in **History**.

Audio stays on your Mac and is held in memory during dictation. Babble ships without model weights. If you’re upgrading from an earlier build and the two retired `.gguf` files exist in `~/Library/Application Support/Babble/Models`, **Move Previous Model Downloads to Trash** appears in the menu.

## Build and test from source

Install Xcode 26 or newer, or its Command Line Tools, for the macOS 26+ SDK. Packaging requires Python 3 and installs `dmgbuild` into `.build/dmg-tools` on first run (internet required).

```sh
swift test          # run unit tests (BabbleCore)
./build.sh          # build/Babble.app (release)
./build.sh debug    # build/Babble.app (debug)
./package.sh        # build/Babble.dmg
open build/Babble.app
```

Babble is released under the [MIT license](LICENSE).
