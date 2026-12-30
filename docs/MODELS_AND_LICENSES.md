# Models, runtime, licences and platform support

## Hardware and OS matrix

| | Apple silicon, macOS 14–15 | Apple silicon, macOS 26+ | Intel Mac |
| --- | --- | --- | --- |
| App | Builds for macOS 14 (not yet run on 14/15) | **Tested on macOS 27, M4 Pro** | Not built or supported |
| Whisper (MLX) | Expected (MLX wheels exist for macOS 14+) | **Tested** | Not supported (MLX is Apple silicon only) |
| Apple dictation engine | Not available | Available (54 locales seen on test Mac) | — |

The release build is arm64 only. Do not advertise Intel support.

## Components

| Component | Version | Licence | How it reaches the user |
| --- | --- | --- | --- |
| Saidright source | 2.0.0 | **Apache-2.0** (`LICENSE`, `NOTICE`) | GitHub |
| OpenAI Whisper large-v3-turbo weights | MLX conversion `mlx-community/whisper-large-v3-turbo` @ `a4aaeec0` | MIT (Whisper); conversion published under the same terms on Hugging Face | Downloaded by the app from Hugging Face on request, SHA-256 checked against the repository metadata; not bundled |
| transcribe.cpp with ggml | 0.6.0 @ `fcdf11ce` | MIT | Built from source by `scripts/build-engine.sh`, linked into the app |
| llama.cpp (`saidright-text`) | 1.2.0 | MIT | Built from source by `scripts/build-text-helper.sh`, a separate program in `Contents/Helpers` |
| Onest | — | SIL OFL 1.1 | On the product page only; the app uses the system font |
| GigaAM Multilingual v2 | GGUF | MIT, Salute Developers | Downloaded on request, SHA-256 checked |
| Hy-MT3 1.8B | GGUF | Apache-2.0, Tencent (licence file read 2026-12-29) | Downloaded on request, SHA-256 checked |
| Gemma 4 E2B | GGUF | Apache-2.0, Google | Downloaded on request, SHA-256 checked |
| Silero VAD | ggml conversion | MIT | Bundled (`Resources/silero-vad.bin`, 0.9 MB) |
| mlx-whisper | 0.4.3 | MIT | Installed from PyPI via the hashed lock |
| MLX | 0.32.4 | MIT | PyPI |
| numpy, scipy, numba, llvmlite, tiktoken, huggingface_hub, soundfile, tqdm, … | see `Runtime/requirements.lock` | BSD/MIT/Apache-2.0 (verify per package before redistribution) | PyPI, `--require-hashes` |
| libsndfile (inside the soundfile wheel) | — | LGPL-2.1 | PyPI wheel; dynamically loaded by Python |
| uv | 0.11.14 | MIT / Apache-2.0 | Downloaded from GitHub releases, SHA-256 pinned in `RuntimeInstaller` |
| Python | 3.11 (python-build-standalone via uv) | PSF | Downloaded by uv |
| Apple Speech, AVFoundation | system | Apple SDK terms | Part of macOS |
| macOS voices (TTS, test fixtures) | system | Apple licence | Not redistributed; fixtures are generated locally and not committed |

Nothing third-party is presented as Saidright's own work.

`torch` is deliberately not installed: `mlx_whisper` only imports it for checkpoint conversion (`torch_whisper.py`). This saves ~530 MB compared with the Govori setup.

## Model options offered in the app

Separate roles: **speech recognition** (always local) and **text editing / learning** (optional; local or cloud).

| Role | Option | Download | Memory (estimate) | Languages | Status |
| --- | --- | --- | --- | --- | --- |
| Speech | **GigaAM Multilingual v2 ru+en, Q4_K_M (recommended)**, `egorsok/gigaam-multilingual-v2-ruen-e2e-rnnt-gguf` @ `fef088b3`, native engine | 0.47 GB, no runtime | ≈0.7 GB measured | 21 languages, no Ukrainian, Chinese, Japanese, Korean, Turkish, Arabic, Hebrew or Hindi; mixed ru+en | Tested here, see eval/results/2026-12-29-native-engine.md |
| Speech | Whisper large-v3-turbo Q5_K_M, `handy-computer/whisper-large-v3-turbo-gguf` @ `18ada752`, native engine | 0.62 GB, no runtime | not measured separately | Whisper's languages | Tested here: Ukrainian, Chinese, Japanese |
| Speech | Whisper large-v3-turbo, `mlx-community/whisper-large-v3-turbo` @ `a4aaeec0` | 1.61 GB + 0.65 GB runtime | ≈2.2 GB | Whisper's 99 languages; mixed speech handled by the worker's per-region language ID | Tested here (RU/EN/DE/ZH synthetic set) |
| Speech | NVIDIA Parakeet TDT 0.6B v3, `mlx-community/parakeet-tdt-0.6b-v3` @ `ed2b7e8c` (CC-BY-4.0) via parakeet-mlx 0.5.3 (Apache-2.0) | 2.51 GB + 0.56 GB own runtime (`Runtime-Parakeet`, `Runtime/requirements-parakeet.lock`) | ≈1.1 GB measured | 25 European languages (official card), no Chinese; one language per recording | Tested here: FLEURS RU/EN/DE + synthetic, see eval/results/2026-10-16-parakeet-vs-whisper.md |
| Speech | Whisper small, `mlx-community/whisper-small-mlx` @ `45f39159` | 0.48 GB + runtime | ≈0.9 GB | same set, clearly lower accuracy outside English | Offered; **not tested here** |
| Speech | Apple on-device (SpeechAnalyzer/DictationTranscriber, macOS 26+) | system language pack | system | one locale per mode; mixed speech fails | Tested (English); per mode |
| Translation | **Hy-MT3 1.8B Q4_K_M**, `tencent/Hy-MT3-1.8B-GGUF` | 1.35 GB | ≈0.3 GB + mapped file, measured | all 25 languages of the app | Tested here in 8 directions, see eval/results/2026-12-29-translation.md |
| Text | **Gemma 4 E2B QAT Q4_K_XL**, `unsloth/gemma-4-E2B-it-qat-GGUF` @ `66a399f6` | 2.62 GB | ≈0.3 GB + mapped file, measured | multilingual | Tested here in RU/EN, see eval/results/2026-12-29-editing-model.md; also writes the translation styles |
| Text | Any OpenAI-compatible server, Ollama included | — | — | — | Set up by the person; not installed by the app since 2.0 |
| Text | **Groq `openai/gpt-oss-120b` (default)** — Chat Completions, strict JSON schema, reasoning effort “low” | — | — | RU/EN/mixed: passed every faithfulness check; ≈0.4 s per short phrase | Tested with a real free key (`eval/results/2026-10-18-editing-speed.md`); free tier ≈1 000 requests and 200 000 tokens a day |
| Text | OpenAI `gpt-6-luna` (Responses API, strict JSON schema) | — | — | ≈1.0 s per short phrase | Tested with a real key |

Sizes were read on 2026-10-16 from the Hugging Face API (`/api/models/<repo>?blobs=true`, pinned revision) and the Ollama registry manifests (`registry.ollama.ai/v2/library/<name>/manifests/<tag>`). Downloads are checked against each file's published SHA-256.

Parakeet is used by modes set to “Automatic” (the default for new modes) when it is installed and the mode has exactly one supported language, or when chosen explicitly per mode. Its English/Russian numbers are written as digits by `NumberNormalizer` (German not yet). It fits a mode with exactly one supported language; with several languages the editor warns that a switch inside one recording can be dropped or transliterated; unsupported languages (e.g. Chinese) are flagged. Its environment is separate from Whisper's, so installing or removing it never changes the Whisper runtime. CC-BY-4.0 requires attribution to NVIDIA in About/Acknowledgements before any public release.

Recommendation logic (`ModelCatalog.recommendedWhisper`): large-v3-turbo for anything other than English-only; small only for English-only on Macs with less than 12 GB memory.

### Evaluated, not offered yet

- Whisper large-v3 (3.1 GB): slower than turbo for little gain in dictation.
- Whisper base (0.14 GB): too inaccurate for Russian and mixed speech to recommend.

## Distribution approach

The app does not bundle Python or weights. The introduction offers the models one by one (disk space checked, cancellable, continued after an interruption or a restart, integrity-checked). The Python engines are kept for people who already have them. If Govori 0.2 is present, its runtime and model are used in place (no duplicate gigabytes). Apple dictation needs no install beyond a system language asset.

Before a public release: produce an SBOM from the lock (`uv pip compile` output + licence fields), include licence texts in the app's About/Acknowledgements, and re-verify the Hugging Face repository licence card.

## Source licence recommendation

**Apache-2.0** for the app: permissive (portfolio-friendly, contributions easy), explicit patent grant, compatible with all dependencies above. MIT would also work. GPL-3.0 would be needed only to reuse code from GPL projects such as VoiceInk, which this project does not do. Chosen: Apache-2.0 (`LICENSE`, `NOTICE`), 2026-10-16.
