# Translation on the Mac, 2026-12-29

Question: what should translate a dictation on a Mac with 8 GB of memory, without sending the text anywhere?

**Material.** 24 parallel sentences of the FLEURS test set for each of eight directions (ru→en, en→ru, ru→de, ru→es, ru→zh, ru→ja, uk→en, en→uk), plus 18 short everyday phrases read by eye. Machine: M4 Pro, 24 GB, macOS 27.

**Score.** Average of character 1–6-gram F2 (chrF without the word part) against one human translation. It rewards similar wording, so small differences mean little; empty or wrong-language output would show clearly.

| Translator | ru→en | en→ru | ru→de | ru→es | ru→zh | ru→ja | uk→en | en→uk | all | median | p90 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Hy-MT3 1.8B Q4_K_M | 60 | 58 | 53 | 50 | 28 | 27 | 58 | 56 | **48.3** | **0.40 s** | 0.69 s |
| Apple Translation, high fidelity | 58 | 52 | 52 | 51 | 23 | 29 | 59 | 48 | 46.2 | 0.75 s | 1.12 s |

Both rows use the same 180 sentences: the time limit of the run left out 12 of the 24 for en→uk. On the 57 sentences that `qwen3:8b` also translated: Hy-MT3 46.5, `qwen3:8b` 45.5 (1.24 s), Apple 43.9.

**By eye.** Apple made grammar mistakes in Ukrainian and Russian ("Ваша столик") and once changed a name (Petrova → Petrovova). Hy-MT3 made none of these, but it is not flawless: "move the settlement" for a hotel check-in, "all evening" for "in the evening".

**Memory.** Helper process 0.29 GB plus the 1.35 GB model file, which macOS maps and can drop. Start: about 6 s the first time after a build or restart, 0.35 s after that.

**Decision.** Hy-MT3 is the recommended download. Without it macOS translates; a text provider is used only for pairs neither can do.

**Not tested.** An 8 GB Mac, an M1, long real dictations, the other languages in the list.
