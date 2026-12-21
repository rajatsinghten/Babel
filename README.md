<p align="center">
  <img src="Babble.png" width="144" alt="White radio-wave icon on a navy tile">
</p>

<h1 align="center">Babel</h1>

<p align="center">Babble is an on-device dictation app for the macOS menu bar.</p>

Hold a shortcut, speak, and release to insert text into the app you’re using. Babble requires an Apple Silicon Mac running macOS 14 Sonoma or later.

## Get started

1. Download [Babble.dmg](https://github.com/rajatsinghten/Babel/releases/latest/download/Babble.dmg), open it, and drag **Babble** into **Applications**.
2. Open Babble and allow **Microphone** access. On a Mac using the legacy recognizer, also allow **Speech Recognition** when prompted.
3. For automatic paste, open **Permissions & Paste Test**. Use **System & App Protection Override** on macOS 27.3 and later, or **Accessibility** on earlier releases. **Test Paste in TextEdit** confirms whether text reaches a separate app.
4. Hold **⌃⌥⌘R**, speak, and release. You can change the shortcut or start and stop dictation from the menu.

## Speech and formatting

- **Dictation** uses Apple’s on-device Speech framework and the Mac’s current locale. On macOS 26 and later, Babble uses SpeechAnalyzer when it supports the locale. macOS may download the Apple-managed speech assets on first use. Hold the shortcut again once setup finishes if you released it while waiting. Earlier releases and locales that SpeechAnalyzer does not support use Apple’s legacy on-device recognizer, where available, with recordings capped at 50 seconds.
- **Smart Formatting** uses the on-device Apple Intelligence model on supported Macs with macOS 26 or later. Enable Apple Intelligence in System Settings, then select **Smart Formatting** from Babble’s menu. Babble gives each transcript a prompt for punctuation, quotation marks and list layout. It keeps the original transcript if the model is unavailable, takes too long, or changes the recognized words.
- **Dictionary and snippets** are editable in **Dictation Library**. Add names for Apple Speech to prioritize or expand spoken phrases into text after dictation.
- **Clipboard and history.** Automatic paste restores the clipboard when possible. If paste is unavailable, Babble opens a copy window. Opt in to store up to 50 transcripts locally.

Audio stays on your Mac and is held in memory during dictation. Babble ships without model weights. If you’re upgrading from an earlier build, choose **Move Previous Model Downloads to Trash** from the menu to remove the two retired model files.

## Build from source

Install Xcode 26 or newer, or its Command Line Tools, for the macOS 26+ SDK. Packaging also requires Python 3 and installs dmgbuild in an isolated build environment.

```sh
./build.sh          # build/Babble.app
./build.sh debug    # debug build
./package.sh        # build/Babble.dmg
open build/Babble.app
```

Babel is released under the [MIT license](LICENSE).
