#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="SottoVoice"
BUNDLE_ID="com.sottovoice.SottoVoice"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA="$ROOT_DIR/.local-build"
APP_BUNDLE="$DERIVED_DATA/Build/Products/Debug/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cd "$ROOT_DIR"

stop_running_app() {
  local -a pids=()
  local pid
  while read -r pid; do
    [[ -n "$pid" ]] || continue
    pids+=("$pid")
    kill "$pid" >/dev/null 2>&1 || true
  done < <(pgrep -f "/${APP_NAME}\\.app/Contents/(MacOS/${APP_NAME}|Resources/LocalLLM/llama-server)([[:space:]]|$)" || true)

  [[ ${#pids[@]} -eq 0 ]] && return
  sleep 0.5

  for pid in "${pids[@]}"; do
    if kill -0 "$pid" >/dev/null 2>&1; then
      kill -KILL "$pid" >/dev/null 2>&1 || true
    fi
  done
}

find_built_app_pid() {
  pgrep -f "^${APP_BINARY}([[:space:]]|$)" | head -n 1
}

stop_running_app

make setup

xcodebuild \
  -project SottoVoice.xcodeproj \
  -scheme SottoVoice \
  -configuration Debug \
  -derivedDataPath "$DERIVED_DATA" \
  -packageAuthorizationProvider netrc \
  -xcconfig LocalBuild.xcconfig \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
  DEVELOPMENT_TEAM="" \
  CODE_SIGN_ENTITLEMENTS="$ROOT_DIR/VoiceInk/VoiceInk.local.entitlements" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) LOCAL_BUILD' \
  build

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 2
    APP_PID="$(find_built_app_pid || true)"
    if [[ -z "$APP_PID" ]]; then
      echo "$APP_NAME failed to launch from $APP_BUNDLE" >&2
      exit 1
    fi
    echo "$APP_NAME is running from $APP_BUNDLE (pid $APP_PID)"
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
