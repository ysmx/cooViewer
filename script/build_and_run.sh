#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="cooViewer"
BUNDLE_ID="jp.coo.cooViewer.beta"
PROJECT="cooViewer.xcodeproj"
SCHEME="cooViewer"
CONFIGURATION="Release"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA_PATH="${COOVIEWER_DERIVED_DATA:-/tmp/cooViewer-release-derived}"
# Signed bundles must stay outside iCloud, which can attach Finder metadata.
BUILD_ROOT="${COOVIEWER_BUILD_ROOT:-/tmp/cooViewer-release-products}"
APP_BUNDLE="$BUILD_ROOT/$CONFIGURATION/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# The installed reader and this build have the same executable name.
running_build() {
  local pid executable
  while read -r pid executable; do
    if [[ "$executable" -ef "$APP_BINARY" ]]; then
      printf '%s\n' "$pid"
    fi
  done < <(/bin/ps -ax -o pid=,comm=)
}

build_app() {
  xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    SYMROOT="$BUILD_ROOT" \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    build
}

open_app() {
  sleep 1
  if /usr/bin/open -n "$APP_BUNDLE"; then
    return 0
  fi
  sleep 1
  /usr/bin/open -n "$APP_BUNDLE"
}

if [[ "$MODE" != "--build" ]]; then
  while read -r pid; do
    kill "$pid"
  done < <(running_build)
fi
build_app

case "$MODE" in
  --build)
    printf '%s\n' "$APP_BUNDLE"
    ;;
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
    sleep 1
    [[ -n "$(running_build)" ]]
    ;;
  *)
    echo "usage: $0 [run|--build|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
