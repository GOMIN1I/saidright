#!/bin/zsh
# Builds Vendor/saidright-text: the llama.cpp server as one static program (Metal, Apple silicon),
# from a pinned commit. Does nothing when the program for that commit is already there.
#
#   scripts/build-text-helper.sh
#   SAIDRIGHT_LLAMA_SOURCE=/path/to/llama.cpp scripts/build-text-helper.sh   use a local checkout
#
# Needs Xcode command line tools and CMake (`brew install cmake`); falls back to `uvx cmake`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="https://github.com/ggml-org/llama.cpp.git"
TAG="v1.2.0"
COMMIT="7b923e60af99239b876f33c192b736623ab573cf"
OUT="$ROOT/Vendor/saidright-text"
STAMP="$ROOT/Vendor/.saidright-text.commit"

if [[ -x "$OUT" && -f "$STAMP" && "$(cat "$STAMP")" == "$COMMIT" ]]; then exit 0; fi

if command -v cmake >/dev/null 2>&1; then CMAKE=(cmake)
elif command -v uvx >/dev/null 2>&1; then CMAKE=(uvx --from cmake cmake)
else echo "CMake is required: brew install cmake" >&2; exit 1; fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SOURCE="${SAIDRIGHT_LLAMA_SOURCE:-}"
if [[ -z "$SOURCE" ]]; then
  SOURCE="$WORK/source"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$TAG" "$REPO" "$SOURCE" 2>/dev/null
fi
[[ "$(git -C "$SOURCE" rev-parse HEAD)" == "$COMMIT" ]] || { echo "llama.cpp is not at $COMMIT" >&2; exit 1; }

# No web page, no HTTPS client, no downloads: it only answers Saidright on this Mac.
"${CMAKE[@]}" -S "$SOURCE" -B "$WORK/build" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DBUILD_SHARED_LIBS=OFF \
  -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON \
  -DLLAMA_BUILD_SERVER=ON -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_APP=OFF \
  -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_BUILD_HTML=OFF -DLLAMA_OPENSSL=OFF > "$WORK/configure.log" 2>&1 || { tail -20 "$WORK/configure.log" >&2; exit 1; }
"${CMAKE[@]}" --build "$WORK/build" --target llama-server -j "$(sysctl -n hw.perflevel0.physicalcpu)" > "$WORK/build.log" 2>&1 || { tail -40 "$WORK/build.log" >&2; exit 1; }

if otool -L "$WORK/build/bin/llama-server" | tail -n +2 | grep -vqE '^[[:space:]]+(/usr/lib/|/System/Library/)'; then
  echo "error: the helper needs a library that is not part of macOS" >&2
  exit 1
fi
strip -x -o "$OUT" "$WORK/build/bin/llama-server"
echo "$COMMIT" > "$STAMP"
echo "Built $OUT ($TAG)"
