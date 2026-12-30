# Roadmap

Ordered by value to everyday use. Items move only when verified. Status as of the 2.0 branch (2026-12-29).

## Next (needs a person or an account)
- Measure 2.0 on an M1 and on a Mac with 8 GB; both are promised as the target and neither has been measured.
- Live test of 2.0 with a real voice, including changing the languages while speaking.
- Upload the social preview image (Settings → General → Social preview) and enable the `main` ruleset (docs/GITHUB.md).
- Clean-install check on a separate macOS user (the isolated-folder install already passes).
- Natural-speech evaluation with consented recordings (owner + volunteers), AirPods/Bluetooth, noisy rooms; extend `scripts/compare-asr.py` results with sample counts.
- Real VoiceOver pass over the capsule card and settings; multi-display and full-screen-app check.
- OpenAI editing/feedback with a real key; tune prompts on a small labelled set of learner sentences.
- macOS 14/15 smoke test (the package declares macOS 14).

## Next (engineering)
- Parakeet vocabulary hints are not supported by the model; consider light post-processing for personal terms.
- Single English words inside Russian sentences are occasionally misheard (“Slack” → “слог”, “README” → “Redmi”); language-gated Parakeet makes this worse (measured), so improvements must stay inside Whisper (vocabulary hints, post-correction).
- Number normalisation beyond RU/EN/DE (ordinal numbers, times like “quarter past”).
- Streaming partial results in the capsule for long dictations (the recognised-ahead text is already available).
- Plain English is still better with Whisper large-v3-turbo (5.3 against 6.8 % word errors); close the gap.
- Offer a larger translation model on Macs with more memory.
- Tables with the model on the Mac.
- Sparkle or GitHub-Releases update check.
- Run the GitHub workflows once and add the green checks to the ruleset (docs/GITHUB.md).

## Later
- Per-app automatic mode selection (opt-in).
- Undo the last insertion where the target app supports it.
- Practice session that groups confirmed recurring topics, with adjustable frequency and no streak pressure.
- Traditional Chinese, Spanish, French UI (only with complete, reviewed translations).
- Notarized DMG (needs a paid Apple Developer membership; intentionally skipped for the free release).

## Not planned
- Pronunciation/fluency/CEFR scores from transcripts.
- Accounts, cloud sync, social features.
