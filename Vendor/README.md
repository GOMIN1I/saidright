# Vendored engines

- `TranscribeCpp/`: the Swift wrapper of [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) v0.6.0 (MIT, see `TranscribeCpp/LICENSE`), copied unchanged from `bindings/swift/Sources/TranscribeCpp`.
- `CTranscribe.xcframework`: the native engine as a static library. It is not committed; `scripts/build-engine.sh` builds it from the pinned tag.

The library is linked statically on purpose. The public build is signed ad hoc with the hardened runtime, and macOS refuses to load an embedded dynamic framework into such an app. Linking it into the binary keeps library validation on.

- `saidright-text`: the program that runs the text models, `llama-server` from [llama.cpp](https://github.com/ggml-org/llama.cpp) v1.2.0 (MIT). It is not committed; `scripts/build-text-helper.sh` builds it from the pinned commit. `scripts/build-app.sh` copies it to `Contents/Helpers` and signs it with the hardened runtime. It is a separate program because both engines bring their own copy of ggml, and so that its memory is gone when it stops.
