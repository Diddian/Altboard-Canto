#!/bin/bash

set -euo pipefail

RUNTIME_SWIFT="$(dirname "$0")/../Shared/LlamaRuntime.swift"
BUILD_NUMBER="$(sed -n 's/.*static let buildNumber = \([0-9][0-9]*\).*/\1/p' "$RUNTIME_SWIFT")"
[ -n "$BUILD_NUMBER" ] || { echo "ERROR: no buildNumber in $RUNTIME_SWIFT" >&2; exit 1; }
LLAMA_VERSION="b${BUILD_NUMBER}"
XCFRAMEWORK_URL="https://github.com/ggml-org/llama.cpp/releases/download/${LLAMA_VERSION}/llama-${LLAMA_VERSION}-xcframework.zip"
DEST_DIR="$(dirname "$0")/../Packages/LlamaCpp"
XCFRAMEWORK_PATH="${DEST_DIR}/llama.xcframework"

verify_runtime() {
  if [ "$BUILD_NUMBER" = 11960 ]; then
    local binary
    binary="$(find "$XCFRAMEWORK_PATH" -type f -name llama -print -quit)"
    if [ -z "$binary" ] || ! strings "$binary" | grep -Fx '8642541b2' >/dev/null; then
      echo "ERROR: existing llama.xcframework does not match b11960; supply the pinned framework." >&2
      exit 1
    fi
  fi
}

if [ -d "$XCFRAMEWORK_PATH" ]; then
  verify_runtime
  echo "llama.xcframework already exists at ${XCFRAMEWORK_PATH}"
  echo "To re-download, remove it first: rm -rf ${XCFRAMEWORK_PATH}"
  exit 0
fi

echo "Downloading llama.cpp ${LLAMA_VERSION} XCFramework..."
TMPFILE=$(mktemp /tmp/llama-xcframework-XXXXXX.zip)
trap 'rm -f "$TMPFILE"' EXIT

curl --fail --location --retry 2 -o "$TMPFILE" "$XCFRAMEWORK_URL"

# Recovered exact #354 dependency: publisher release b11960 asset digest.
if [ "$BUILD_NUMBER" = 11960 ]; then
    printf '%s  %s\n' 'feba05e0b7cb5e682ae3354abb455bf9723ae2cc95c69e24d073264e6a34d759' "$TMPFILE" | shasum -a 256 -c -
fi

echo "Extracting..."
unzip -q -o "$TMPFILE" -d "$DEST_DIR"

if [ -d "${DEST_DIR}/build-apple/llama.xcframework" ]; then
  mv "${DEST_DIR}/build-apple/llama.xcframework" "$XCFRAMEWORK_PATH"
  rm -rf "${DEST_DIR}/build-apple"
fi

if [ ! -d "$XCFRAMEWORK_PATH" ]; then
  echo "ERROR: xcframework not found at ${XCFRAMEWORK_PATH} after extraction"
  echo "Contents of ${DEST_DIR}:"
  ls -la "$DEST_DIR"
  exit 1
fi

verify_runtime
echo "Done. XCFramework at: ${XCFRAMEWORK_PATH}"
