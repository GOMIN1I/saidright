# A native recogniser instead of the Python workers (2026-12-29)

Goal: the accuracy of the best recognisers on a Mac with 8 GB of memory. MacBook Pro M4 Pro, 24 GB, macOS 27. Nothing here was measured on an M1 or on a Mac with 8 GB.

## What was chosen

One engine inside the app (transcribe.cpp 0.6.0, ggml/Metal, statically linked) and two models:

- **GigaAM Multilingual v2, ru+en, Q4_K_M** (465 MB, MIT) for modes whose languages it covers.
- **Whisper large-v3-turbo, Q5_K_M** (620 MB, MIT) for the other languages (Ukrainian, Chinese, Japanese, …), with Silero VAD in front so silence never becomes text.

Around GigaAM: recordings are cut in pauses into pieces of at most 15 s (longer pieces lost whole sentences), and voiced gaps without words are recognised once more; that second text is used only when its script differs from its surroundings, which is how a dropped English sentence inside Russian comes back.

## Held-out recordings

152 clips, not used for any tuning: 40 ru, 40 en, 20 de, 20 fr (FLEURS), 16 ru/en switches, 16 Russian phrases with English words. Word error rate, lower is better; median seconds per clip.

| Engine | ru | en | de | fr | switches (Latin words kept) | English words in Russian |
| --- | --- | --- | --- | --- | --- | --- |
| **New engine** | **3.2 %** 0.11 s | 6.8 % 0.09 s | **3.7 %** | 10.8 % | 7.6 % (302/328) 0.23 s | **16.9 %** (25/44) |
| Whisper turbo, MLX (1.2.0) | 3.7 % 0.60 s | **5.3 %** 0.47 s | 5.5 % | 11.0 % | **7.0 %** (307/328) 1.67 s | 18.5 % (22/44) |
| Parakeet v3, MLX (1.2.0) | 7.6 % | 6.6 % | 4.5 % | **10.1 %** | 28.6 % | 37.9 % (0/44) |
| Parakeet Ultra Q8 | 4.2 % | 5.9 % | 4.2 % | 10.4 % | 20.7 % | 27.4 % |
| TinyASR (WASM, 1 thread) | 5.1 % | 9.0 % | – | – | 28.4 % | 28.2 % |

The gain is speed and size at Whisper's level of accuracy, not higher accuracy everywhere: plain English is worse than Whisper turbo, switches are about equal. The samples are small; differences below about one point mean little.

| | New engine | Whisper worker (1.2.0) |
| --- | --- | --- |
| Memory | 0.26 GB peak + 0.47 GB model file, about 0.7 GB | about 1.9 GB |
| Download | 0.47 GB | 1.6 GB + 0.65 GB Python runtime |
| Wait after the stop (median; longest) | 0.08–0.11 s; 0.17 s | 0.47–1.67 s per clip |
| 28 s / 83 s real recordings | 0.52 s / 1.38 s | 3.87 s / 9.17 s |

Recognising while the person speaks gave the same text in all 254 + 80 recordings. On the CPU alone the engine is 14× (4 threads) to 22× (8 threads) faster than real time.

Punctuation after correctly recognised words (held-out ru / en): commas found 87 / 79 %, sentence ends 93 / 95 %, capitals 97 / 92 %; Whisper: 81 / 74, 100 / 98, 95 / 94 %.

## Other languages

| | Whisper Q5 (native) | TinyASR | Nemotron 3.5 |
| --- | --- | --- | --- |
| Ukrainian, word errors | 8.1–8.5 % | **6.4 %** | 16.9 % |
| Chinese, character errors | **3.9–4.0 %** | – | 15.3 % |
| Japanese, character errors | **5.8–6.4 %** | – | 13.7 % |

TinyASR (32 MB) is not the default because it is clearly weaker on Russian, English and mixed speech. It is the best of the three on Ukrainian and a candidate for a light option. Without the VAD Whisper invented text on silence; with it 9 of 9 silent or noisy clips stay empty and none of 70 speech clips was lost.

## Editing

Most of the waiting in 1.2.0 was the editor, not recognition. Since the recogniser punctuates, the light level is now done by rules and needs no model (0 s); a model is asked only for lists and tables. `Correct` and `Rewrite` still need one.

A fresh exam (32 sentences: 19 grammar errors to fix, 16 correct sentences to leave alone), after the app's own checks:

| Editor | Errors fixed | Correct sentences untouched | Edits refused | Median |
| --- | --- | --- | --- | --- |
| `qwen3:8b` (5.2 GB) | 14/19 | 15/16 | 4/32 | 0.70 s |
| `qwen3.5:2b` (3.1 GB, 7.1 GB loaded) | 6/19 | 11/16 | 10/32 | 0.28 s |

The older 90 checks alone are misleading: `qwen3.5:2b` passes them after the app's checks, yet it hardly fixes anything and damages correct sentences. Raw transcripts are the safer default when a Mac has no room for a good editor.

## The whole app, 1.2.0 against this branch

Same two synthetic recordings (Russian with a date and numbers, 7.6 s; Russian and English mixed, 6.8 s), same settings, local `qwen3:8b` in memory, seconds from the stop to the final text, one run each:

| | 1.2.0 | This branch |
| --- | --- | --- |
| Light | 2.49 / 4.96 | 0.14 / 0.13 |
| Correct | 1.93 / 4.07 | 1.47 / 1.14 |

In the mixed recording 1.2.0 heard "pushed", the new engine "push".

A sentence with commas is no longer mistaken for a list: the layout model is asked for 25 instead of 47 of the 152 held-out texts.

## Not measured yet

An M1 or an 8 GB Mac, real microphones beyond the owner's few recordings, and the model download inside the app.

## Reproduce

`swift run -c release EngineEval <model.gguf> <items.json> <results.json>`; `EngineEval --guard <rows.json> <results.json>` applies the app's checks to an editing run from `scripts/eval-editing.py`. FLEURS (CC BY 4.0) is not redistributed.
