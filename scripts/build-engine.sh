#!/bin/zsh
# Builds Vendor/CTranscribe.xcframework (transcribe.cpp, Metal, Apple silicon, static) from a
# pinned commit. Does nothing when the library for that commit is already there.
#
#   scripts/build-engine.sh
#   SAIDRIGHT_ENGINE_SOURCE=/path/to/transcribe.cpp scripts/build-engine.sh   use a local checkout
#
# Needs Xcode command line tools and CMake (`brew install cmake`); falls back to `uvx cmake`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="https://github.com/handy-computer/transcribe.cpp.git"
TAG="v0.6.0"
COMMIT="fcdf11ce393741db1bf7a84c9d3b6d74c6684866"
OUT="$ROOT/Vendor/CTranscribe.xcframework"
STAMP="$OUT/.commit"

if [[ -f "$STAMP" && "$(cat "$STAMP")" == "$COMMIT" ]]; then exit 0; fi

if command -v cmake >/dev/null 2>&1; then CMAKE=(cmake)
elif command -v uvx >/dev/null 2>&1; then CMAKE=(uvx --from cmake cmake)
else echo "CMake is required: brew install cmake" >&2; exit 1; fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SOURCE="${SAIDRIGHT_ENGINE_SOURCE:-}"
if [[ -z "$SOURCE" ]]; then
  SOURCE="$WORK/source"
  git clone --quiet --depth 1 --branch "$TAG" --recurse-submodules --shallow-submodules "$REPO" "$SOURCE"
fi
[[ "$(git -C "$SOURCE" rev-parse HEAD)" == "$COMMIT" ]] || { echo "transcribe.cpp is not at $COMMIT" >&2; exit 1; }

"${CMAKE[@]}" -S "$SOURCE" -B "$WORK/build" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DTRANSCRIBE_BUILD_SHARED=OFF -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF \
  -DTRANSCRIBE_BUILD_TOOLS=OFF -DTRANSCRIBE_INSTALL=OFF -DTRANSCRIBE_USE_OPENMP=OFF \
  -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF \
  -DTRANSCRIBE_METAL=ON -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON > "$WORK/configure.log" 2>&1 || { tail -20 "$WORK/configure.log" >&2; exit 1; }
"${CMAKE[@]}" --build "$WORK/build" -j "$(sysctl -n hw.perflevel0.physicalcpu)" > "$WORK/build.log" 2>&1 || { tail -40 "$WORK/build.log" >&2; exit 1; }

# One relocatable object holds every archive member, so Objective-C classes of the Metal backend
# are always linked in and same-named objects of different model families are all kept.
ARCHIVES=()
for a in "$WORK"/build/**/*.a; do ARCHIVES+=(-force_load "$a"); done
ld -r -arch arm64 -platform_version macos 14.0 14.0 "${ARCHIVES[@]}" -o "$WORK/engine.o"
libtool -static -o "$WORK/libCTranscribe.a" "$WORK/engine.o"

HEADERS="$WORK/headers"
mkdir -p "$HEADERS"
cp -R "$SOURCE/include/transcribe.h" "$SOURCE/include/transcribe" "$HEADERS/"
{
  echo "module CTranscribe {"
  echo '    header "transcribe.h"'
  for h in "$HEADERS"/transcribe/*.h; do echo "    header \"transcribe/${h:t}\""; done
  echo "    export *"
  echo "}"
} > "$HEADERS/module.modulemap"
rm -rf "$OUT"
xcodebuild -create-xcframework -library "$WORK/libCTranscribe.a" -headers "$HEADERS" -output "$OUT" >/dev/null
echo "$COMMIT" > "$STAMP"
echo "Built $OUT ($TAG)"
