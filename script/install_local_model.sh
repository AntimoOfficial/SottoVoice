#!/usr/bin/env bash
set -euo pipefail

MODEL_DIR="$HOME/Library/Application Support/com.prakashjoshipax.VoiceInk/LocalLLM"
MODEL_PATH="$MODEL_DIR/qwen3-0.6b.gguf"
LEGACY_MODEL="$HOME/.ollama/models/blobs/sha256-7f4030143c1c477224c5434f8272c662a8b042079a0a584f0a27a1684fe2e1fa"
LEGACY_SHA256="7f4030143c1c477224c5434f8272c662a8b042079a0a584f0a27a1684fe2e1fa"
MODEL_URL="https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q8_0.gguf?download=true"
MODEL_SHA256="9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031"

mkdir -p "$MODEL_DIR"

if [[ -s "$MODEL_PATH" ]]; then
  INSTALLED_SHA256="$(shasum -a 256 "$MODEL_PATH" | awk '{print $1}')"
  if [[ "$INSTALLED_SHA256" == "$LEGACY_SHA256" || "$INSTALLED_SHA256" == "$MODEL_SHA256" ]]; then
    echo "Local Qwen model is ready at $MODEL_PATH"
    exit 0
  fi
  echo "The installed Qwen model failed integrity validation; replacing it."
  rm -f "$MODEL_PATH"
fi

if [[ -s "$LEGACY_MODEL" ]]; then
  echo "Migrating the existing Qwen GGUF into SottoVoice storage..."
  echo "$LEGACY_SHA256  $LEGACY_MODEL" | shasum -a 256 --check --status
  cp "$LEGACY_MODEL" "$MODEL_PATH"
else
  echo "Downloading the official Qwen3 0.6B GGUF..."
  curl --fail --location --progress-bar "$MODEL_URL" --output "$MODEL_PATH.part"
  echo "$MODEL_SHA256  $MODEL_PATH.part" | shasum -a 256 --check --status
  mv "$MODEL_PATH.part" "$MODEL_PATH"
fi

echo "Local Qwen model is ready at $MODEL_PATH"
