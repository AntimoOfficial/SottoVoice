#!/usr/bin/env bash
set -euo pipefail

if [[ "${CONFIGURATION:-Debug}" != "Debug" ]]; then
  exit 0
fi

if [[ "${ACTION:-build}" == "clean" ]]; then
  exit 0
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${1:-}"

if [[ -z "$APP_PATH" ]]; then
  echo "usage: $0 /path/to/SottoVoice.app" >&2
  exit 2
fi

if [[ ! -d "$APP_PATH" ]]; then
  exit 0
fi

BUNDLE_IDENTIFIER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Contents/Info.plist")"
DESIGNATED_REQUIREMENT="=designated => identifier \"$BUNDLE_IDENTIFIER\""

codesign --force \
  --sign - \
  --requirements "$DESIGNATED_REQUIREMENT" \
  --entitlements "$ROOT_DIR/VoiceInk/VoiceInk.local.entitlements" \
  "$APP_PATH"

codesign --verify --deep --strict "$APP_PATH"
