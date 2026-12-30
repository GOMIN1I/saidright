<p align="center"><img src="assets/brand/social-preview.png" width="820" alt="Speak your language. Write theirs."></p>

<h1 align="center">Saidright</h1>

<p align="center">Dictation and translation for Mac. Press a key in any app and talk.<br>The text appears at your cursor, in your language or in theirs.</p>

<p align="center"><a href="../../releases/latest"><b>Download for Mac</b></a> · <a href="https://gomin1i.github.io/saidright/">Website</a> · <a href="README.ru.md">Русский</a></p>

<p align="center">Free and open source. Apple silicon, macOS 14 or later.</p>

## Speak one language, write another

<img src="docs/screenshots/readme-card.png" width="412" align="right" alt="The translation card: I speak English, I get Spanish, listening, stays on this Mac">

⌃⌥T opens a small card over whatever you are doing. Choose two languages, speak, press again. The translation is at your cursor.

- The last pair is remembered. Swap it with one click, or change it while you speak.
- Four styles in the same card: **as said**, **casual**, **business** for a client or a company, and **prompt** for an AI assistant, with your conditions as a list.
- 25 languages in any direction, among them Russian, English, Spanish, German, Chinese, Japanese and Ukrainian.
- The translation runs on your Mac once its model is downloaded. If a cloud service would be used, the card says so before you speak.

A small model sometimes picks an odd word. Read important letters before you send them.

<br clear="right">

## Dictate in your own language

- **Works in any app.** Tap right ⌘ or press ⌃⌥Space, speak, tap again. Ordinary shortcuts such as ⌘C never start a recording. Esc cancels.
- **You decide how much may change.** Nothing, only punctuation, real mistakes too, or a rewrite in a tone. Switch modes with ⌃⌥M. If an edit loses a number or a link, your own words stay.
- **Lists and tables from speech.** Name a few tasks and get a checklist, describe steps and get a numbered list. Say “make a table with the columns name, price and stock” and get the table. Such requests follow fixed rules, so they work at once and the same way every time.
- **Careful with your cursor.** If the focus moved while you were speaking, nothing is pasted in the wrong place. The text waits on the clipboard.

## Learn from what you just said

Dictate in the language you are learning. The text goes in first. Then a small card shows one mistake worth fixing (*I am agree → I agree*) and tells you why, in your own language. Correct sentences get no card. If the microphone may be to blame, the tip says so. *Practise later* keeps a correction for review; **Replace** puts the fix into the text.

<p align="center"><img src="docs/screenshots/readme-tip.png" width="400" alt="A tip card: “I am agree” becomes “I agree”, with a short reason and an example"> <img src="docs/screenshots/readme-main.png" width="400" alt="The main window: dark silk, the capsule as a record button, the mode and its languages"></p>

## Models, speed and size

Three small models work inside the app. You download the ones you want.

| Job | Model | Download | Memory | After you stop speaking |
| --- | --- | --- | --- | --- |
| Hearing you | GigaAM Multilingual v2 | 0.47 GB | ≈0.7 GB | ≈0.1 s |
| Other languages (Ukrainian, Chinese, Japanese and more) | compact Whisper large-v3-turbo | 0.62 GB | not measured | not measured separately |
| Translating | Hy-MT3 1.8B | 1.35 GB | ≈0.3 GB + the model file | ≈0.4 s |
| Correcting and tips | Gemma 4 E2B | 2.6 GB | ≈0.3 GB + the model file | ≈1 s in the whole app |

Measured on an M4 Pro with short phrases and loaded models. The first use after a start takes a few seconds longer. **An M1 and a Mac with 8 GB have not been measured yet**; expect them to be slower. macOS can drop the model files from memory when another app needs the space. On Macs with up to 12 GB, translating and correcting take turns in memory.

### Accuracy

Word errors on real speech that was not used for tuning, compared with Whisper large-v3-turbo as used in Saidright 1.x:

| | Russian | English | German | French |
| --- | --- | --- | --- | --- |
| Saidright 2.0 | 3.2 % | 6.8 % | 3.7 % | 10.8 % |
| Whisper large-v3-turbo | 3.7 % | 5.3 % | 5.5 % | 11.0 % |

Whisper is still better at plain English. On 180 sentences in eight directions, translation scored 48.3 (chrF, higher is closer to a human reference) against 46.2 for the one built into macOS. All reports, with their limits: [eval/results](eval/results).

## Privacy

- Speech is always recognised on your Mac.
- Translation and corrections run there too, unless you connect a cloud service (Groq, OpenAI or any compatible server) with your own key. That service then gets the text of a dictation, never the sound.
- *Local-only* in Settings blocks every request to other computers.
- History, recordings and settings are files on your disk; keys are in the Keychain. There is no account and no telemetry.

Details: [docs/PRIVACY.md](docs/PRIVACY.md) and [SECURITY.md](SECURITY.md).

## Install

1. Download `Saidright.dmg` from [Releases](../../releases/latest) and drag Saidright to Applications.
2. Open it once. macOS blocks it, because free builds are not notarised by Apple. Click **Done**.
3. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
4. Follow the introduction. It asks for your languages, downloads the models and explains the three permissions: Microphone, Input Monitoring (for single-key shortcuts) and Accessibility (to paste into other apps).

To verify the download, put `Saidright.dmg.sha256` next to the DMG and run `shasum -a 256 -c Saidright.dmg.sha256`.

## Shortcuts

| Action | Default |
| --- | --- |
| Start or stop dictation | right ⌘, or ⌃⌥Space |
| Translation card | ⌃⌥T |
| Next mode | ⌃⌥M |
| Show or close the last tip | ⌃⌥L |
| Cancel | Esc |

## Limits

- Apple silicon only. Tested mostly on the newest macOS; 14 and 15 are supported but less tested.
- Names, rare words and noisy rooms are still hard. Russian and English can be mixed in one sentence; other mixtures have not been tested.
- A table described in very free words is read by the model on your Mac or your text service. If its answer loses anything you said, your words stay as text.
- Some apps do not show their text to other programs, so Saidright can only report “pasted”. In password fields it copies instead of pasting.
- Pronunciation and accent are not assessed.

The interface is available in English, Russian, German and Simplified Chinese.

## Build from source

Requires Xcode 26 or later and CMake.

```
scripts/check.sh                 # what CI runs: tests, build, strings, scripts, secret scan
scripts/build-app.sh             # → build/Saidright.app
open build/Saidright.app
```

`SAIDRIGHT_SIGN_IDENTITY=- SAIDRIGHT_BUILD_DIR=build/public scripts/build-app.sh` makes an ad hoc signed build for sharing.

## Documentation

[Recognition](docs/RECOGNITION.md) · [Architecture](docs/ARCHITECTURE.md) · [Testing](docs/TESTING.md) · [Models and licences](docs/MODELS_AND_LICENSES.md) · [Privacy](docs/PRIVACY.md) · [Design](docs/DESIGN.md) · [GitHub workflow](docs/GITHUB.md) · [Release](docs/RELEASE.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Licence and credits

Saidright is licensed under the [Apache License 2.0](LICENSE); see [NOTICE](NOTICE). The models are downloaded on request and are not part of the app: GigaAM Multilingual v2 (MIT, Salute Developers), Whisper (MIT, OpenAI), Hy-MT3 (Apache 2.0, Tencent), Gemma 4 (Apache 2.0, Google). Built with [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) and [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT). Typeface of the website: Onest (SIL Open Font Licence). Saidright is not affiliated with these companies or with Apple.
