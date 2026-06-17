#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA="$ROOT_DIR/.local-build"

cd "$ROOT_DIR"

make setup

xcodebuild -quiet \
  -project SottoVoice.xcodeproj \
  -scheme SottoVoice \
  -configuration Debug \
  -derivedDataPath "$DERIVED_DATA" \
  -packageAuthorizationProvider netrc \
  -xcconfig LocalBuild.xcconfig \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:SottoVoiceTests \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
  DEVELOPMENT_TEAM="" \
  CODE_SIGN_ENTITLEMENTS="$ROOT_DIR/VoiceInk/VoiceInk.local.entitlements" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) LOCAL_BUILD' \
  test
