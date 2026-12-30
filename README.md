# LocalScribe

[الشرح بالعربي](README.ar.md) · [Installation](#install) · [Privacy](#privacy) · [Troubleshooting](#troubleshooting)

**Speak Arabic or English and type where your cursor is.** LocalScribe is a menu-bar app for Apple Silicon Macs. It can also turn spoken Egyptian Arabic into an English draft. After setup, the audio and translation models run on your Mac, without an account, API key, or subscription.

| Shortcut | What appears in the text field |
| --- | --- |
| **⌥ Space** (Option + Space) | Your words in the detected language: Arabic or English. |
| **⌥ ⇧ Space** (Option + Shift + Space) | English translated from spoken Arabic. Requires the optional Jais download. |

For example, say **أنا اللي هبعت الإيميل، إنت بس جهزهولي.** With translation on, the result can be:

> I will send the email, you just prepare it for me.

LocalScribe inserts text. It never presses Send or Return. **Review the result**, especially names, prices, times, and instructions like “don't send this yet.”

## Install

This is a **source build**, not a notarized download. You need an Apple Silicon Mac (M1 or newer), macOS 13 or later, and a microphone. Tested on an M2 Ultra with macOS 26.5.2. The optional translation model uses Metal; allow at least 7 GB of disk space for the full setup. We recommend 16 GB of unified memory or more for translation.

### 1. Get the build tools

In Terminal, run `xcode-select --install` if you don't already have Apple's Command Line Tools. Finish that installation before continuing. You'll also need [Homebrew](https://brew.sh/), FFmpeg, and a current stable Rust compiler (Rust 2024 edition, 1.85+). If you already have Rust through rustup, run `rustup update stable` instead of installing a second copy.

```sh
brew install ffmpeg rust
```

The app uses the Swift compiler and `/usr/bin/python3` (3.9+) supplied with Apple's developer tools. No Python packages are needed.

### 2. Build and install dictation

```sh
git clone https://github.com/islamh-mahfouz/LocalScribe.git
cd LocalScribe
make install
```

This builds the Swift app, downloads the required [TinyASR](https://github.com/dkaraush/tinyasr) files (about 71 MB of compressed models) and compiles its Rust library. The app goes in `~/Applications`. The installer won't replace an existing `LocalScribe.app`.

### 3. Optional: add Arabic → English

From the same `LocalScribe` folder, run this **only if you want translation**:

```sh
make translation
```

This downloads [Jais 3 7B Q4_K_M](https://huggingface.co/IFM/Jais-3-7B-GGUF) (5.59 GB) and an Apple Silicon [llama.cpp](https://github.com/ggml-org/llama.cpp) runtime. If the connection drops, run the same command again to resume. The installer verifies the download before using it. If you already have this exact GGUF, use `JAIS_GGUF="/path/to/Jais-3-7B-Q4_K_M.gguf" make translation` to reuse it.

### 4. Open LocalScribe

```sh
open "$HOME/Applications/LocalScribe.app"
```

Look for the waveform icon in the menu bar, not the Dock. If you added translation while the app was open, quit and reopen it.

- **Microphone** lets LocalScribe record when you start dictation.
- **Accessibility** lets it check the focused field and insert the result. Go to **System Settings → Privacy & Security → Accessibility** and enable LocalScribe. If it isn't listed, click **+**, press **⌘ ⇧ G**, and enter `~/Applications/LocalScribe.app`.

Both permissions are controlled by macOS. You can leave Accessibility off and use **Copy last dictation** in the menu instead. Launch at login is optional.

## Use it

1. Click inside an empty TextEdit document for your first test.
2. Press and release a shortcut. Wait for the floating meter, then speak. You don't need to hold the keys.
3. Press the same shortcut again to stop. Keep the same field focused until the text appears.
4. Check the draft, then edit or send it yourself.

Use the waveform menu to **Cancel and discard**, **Copy last dictation**, **Forget last dictation**, or enable **Launch at login**. Recording stops automatically at five minutes. Short clips tend to work best.

### Vocabulary and limitations

- Dictation detects **one language per recording**, not one per word. If you switch between Arabic and English, technical terms may be written phonetically.
- For dictation, use **Edit vocabulary…** to add one literal replacement per line, such as `بايثون = Python`. Disable **Vocabulary corrections** for the uncorrected transcript.
- Translation uses a separate [built-in glossary and time formatter](Helpers/jaistranslate.py). For example, it can turn `الساعة ستة إلا ربع` into `5:45` before translation. These are heuristics, not guarantees. Translation is tuned for Egyptian Arabic, and the models can omit words or change meaning.
- Some applications don't expose an editable field to macOS. Use **Copy last dictation** in those cases. Avoid dictating secrets or using this in password fields.

## Privacy

Setup connects to GitHub and, for translation, Hugging Face. **Dictation and translation do not require a network connection.** There is no analytics or cloud transcription service in this app.

- The microphone records a temporary WAV in `~/Library/Caches/io.github.islamh-mahfouz.localscribe/`. The app removes it after transcription or cancellation and cleans up leftover recording files on the next launch.
- The last result stays in memory for recovery. **Forget last dictation** clears it from the app, not from other apps or the clipboard. If translation fails, the last result can be the original Arabic transcript.
- When direct insertion isn't available, LocalScribe can replace the clipboard and simulate **⌘ V**. Clipboard managers and the destination app may retain or sync text. Their privacy settings still apply.
- Translation uses a private Unix socket, not a TCP port. The worker starts on demand and is configured to unload the model after five idle minutes. The worker process may remain running. To stop it explicitly from this checkout, run `/usr/bin/python3 Helpers/jaistranslate.py --stop`.

## Troubleshooting

| Problem | Try this |
| --- | --- |
| No waveform appears | Check the menu-bar icon. Another utility might own the shortcut. Start dictation from the menu to rule out a conflict. |
| It records but doesn't type | Confirm Accessibility permission for the current app. After rebuilding, remove the old entry, add the new app, then quit and reopen it. Try TextEdit. |
| No transcript | Check **System Settings → Sound → Input**, microphone permission, and `ffmpeg -version`. FFmpeg should be in `/opt/homebrew/bin` or `/usr/local/bin`. |
| Translation isn't available | Run `make translation` in the project folder and restart LocalScribe. Test with `make test-translation`. |
| Rust rejects edition 2024 | Update the Rust toolchain, check `rustc --version`, then retry `make install`. |
| Checksum failed | Delete only the file named in the error. Retry setup; do not skip verification. |

## For contributors

`make build` builds and ad-hoc signs `build/LocalScribe.app`. The [Swift source](Sources/LocalScribe/main.swift) handles hotkeys, audio and insertion. The [Python helpers](Helpers/) connect to the engines. [Setup](scripts/setup.py) pins upstream revisions and SHA-256 checksums. Model weights and prebuilt runtimes are not tracked here.

```sh
/usr/bin/python3 -B -m unittest discover -s Tests -v  # no model downloads
make test              # builds TinyASR; tests Arabic, English and silence
make test-translation  # also installs Jais if needed; tests speech → English
```

The audio smoke tests use the macOS **Majed** and **Samantha** voices. If needed, download them in **System Settings → Accessibility → Read & Speak**. Tests use synthetic speech, not your microphone. They don't exercise the global shortcuts or paste into other apps. For a live check, try both shortcuts in TextEdit and change windows during transcription to check that text isn't pasted into the new window.

Found a problem? [Open an issue](https://github.com/islamh-mahfouz/LocalScribe/issues) with your macOS version, Mac chip, which shortcut you used, and a short **fictional** example. Don't post private recordings, logs with personal information, or secrets.

## Update or uninstall

To update, quit LocalScribe, move the old app aside, then run `git pull --ff-only` and `make install` from the checkout. Reopen the app and recheck permissions.

To uninstall, turn off **Launch at login**, quit, and stop the optional translation worker as described above. In Finder, move `~/Applications/LocalScribe.app`, `~/.local/share/localscribe/` (models), and `~/Library/Caches/io.github.islamh-mahfouz.localscribe/` to the Trash. To erase saved preferences and vocabulary too, run `defaults delete io.github.islamh-mahfouz.localscribe`. Remove LocalScribe from Accessibility settings.

## License and credits

LocalScribe's original code is [MIT licensed](LICENSE). Dependencies and models keep their own licenses: [TinyASR and its models](https://github.com/dkaraush/tinyasr/tree/ded454fb883c967cbb970a866170ada4b7f85fc9) (Apache-2.0), [Silero VAD](https://github.com/snakers4/silero-vad) (MIT), [Jais 3 7B](https://huggingface.co/IFM/Jais-3-7B-GGUF/blob/main/LICENSE) (Apache-2.0), [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/LICENSE) (MIT), and [FFmpeg](https://ffmpeg.org/legal.html) (depends on the build). No third-party model weights are distributed in this repository.
