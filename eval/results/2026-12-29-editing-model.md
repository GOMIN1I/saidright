# Editing model inside the app, 2026-12-29

Which model corrects dictated text on a Mac with 8 GB, without other software? Mac: M4 Pro, 24 GB.
Prompt: the app's "Correct" level. Every answer went through the app's own checks
(`EngineEval --guard`). Two sets of new sentences (ru, en, de, es, fr, mixed ru/en), written for this
test: 47 sentences or places with a mistake, 38 correct sentences that must stay as they are.

| Model | Mistakes fixed | Correct text untouched | Median time | Working memory | Download |
|---|---|---|---|---|---|
| **Gemma 4 E2B QAT (Q4_K_XL)** | 39 / 47 | **36 / 38** | **0.14–0.20 s** | **≈0.3 GB** + mapped file | **2.62 GB** |
| Qwen3.5 4B (Q4_K_M) | **42 / 47** | 32 / 38 | 0.29–0.44 s | 0.56–0.69 GB + mapped file | 2.74 GB |
| qwen3:8b, first set only | 14 / 19 | 15 / 16 | 0.70 s | not measured | 5.2 GB |
| qwen3.5:2b, first set only | 6 / 19 | not usable | | | |
| LFM3, first set only | 2 / 19 | not usable | | | |

Chosen: **Gemma 4 E2B** (Apache-2.0). Qwen fixed three more mistakes, but changed correct text three
times as often, and once turned the meaning around ("приехали с города" became "приехали в город").
A correction nobody notices is worse than a mistake that stays.

Two fixed rules came out of the test (`QuickCleanup.keepingSpelling`): a dropped "ё" and an English
word of mixed speech written in Cyrillic are put back. They were added after these numbers.

## In the app

- Whole path with a 7.6 s Russian recording: recognition 0.12 s, corrected text 1.0 s after the end
  of speech; 4.4 s when the model had to be loaded for the first time.
- `LocalModelIntegrationTests` with the app's own requests: 11 of 13 passed. Spoken tables and lists
  inside a rewritten message do not work with this model, so the app no longer asks it for tables;
  the words stay as prose. Checklists work.
- Language tips take 3–10 s, after the text is already inserted. A new dictation stops an unfinished
  tip, because the model answers one request at a time.

## Limits

The sets are small and written by us; differences of one or two sentences mean nothing. Not measured:
a Mac with 8 GB or an M1. Its memory is about four times slower than this Mac's, so expect the answers
to take several times longer there.
