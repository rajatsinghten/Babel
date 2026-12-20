<p align="center">
  <img src="Babble.png" width="144" alt="White radio-wave icon on a navy tile">
</p>

<h1 align="center">Babel</h1>

<p align="center">Babble is an on-device dictation app for the macOS menu bar.</p>

Hold a shortcut, speak, and release to insert English text into the app you’re using. Babble requires an Apple Silicon Mac running macOS 14 Sonoma or later.

## Get started

1. Open `Babble.dmg` and drag **Babble** into **Applications**.
2. Open Babble, allow Microphone access, and choose **Download Speech Model** from the menu bar. The one-time download is 539 MB.
3. For automatic paste, open **Permissions & Paste Test**. Use **System & App Protection Override** on macOS 27.3 and later, or **Accessibility** on earlier releases. Choose **Test Paste in TextEdit** to confirm it works.
4. Hold **⌃⌥⌘R**, speak, and release. You can change the shortcut or start and stop dictation from the menu.

## Features

- **Local transcription.** Babble uses Utter’s quantized Parakeet TDT model through transcribe.cpp. It processes long recordings in overlapping chunks while you speak.
- **Dictionary and snippets.** Boost names and phrases, or expand spoken shortcuts into text. Both are editable in **Dictation Library**.
- **Optional Smart Formatting.** Utter’s local Qwen cleanup model adjusts punctuation and layout. It downloads separately (397 MB), and Babble keeps the original text if the formatter takes too long or changes the recognized words.
- **Clipboard and history.** Automatic paste restores the clipboard when possible. If paste is unavailable, Babble opens a copy window. Opt in to store up to 50 transcripts locally.

Audio stays on your Mac and is held in memory during dictation. Babble verifies the model downloads and stores them in `~/Library/Application Support/Babble/Models`.

## Build from source

Install Xcode Command Line Tools and CMake. Packaging also requires Python 3. The first build fetches the pinned transcribe.cpp source and llama.cpp helper. Packaging installs dmgbuild in an isolated build environment.

```sh
./build.sh          # build/Babble.app
./build.sh debug    # debug build
./package.sh        # build/Babble.dmg
open build/Babble.app
```

## Credits

- Dictation pipeline and cleanup model from [Utter](https://github.com/Stroiko/utter/tree/e745298c99401e938983bb4d5e23a5da216e44ea) by Stroiko, MIT.
- [NVIDIA Parakeet TDT 0.6B v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) by NVIDIA and the [Q5_K_M GGUF conversion](https://huggingface.co/handy-computer/parakeet-tdt-0.6b-v2-gguf) by handy-computer, CC BY 4.0. Inference uses [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp/tree/v0.6.0), MIT.
- [Utter Cleanup v2](https://github.com/Stroiko/utter/releases/tag/cleanup-model-v2) is a fine-tune of [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B), Apache 2.0, run with [llama.cpp](https://github.com/ggml-org/llama.cpp/releases/tag/b12655), MIT.

Babel is released under the [MIT license](LICENSE). Third-party notices ship in the app bundle.
