#!/bin/bash
# Installs App Volume into /Applications (or ~/Applications if that isn't writable).
# Optional: APP_VOLUME_DIR=/some/folder installs there without quitting or opening the app.
set -euo pipefail

APP="App Volume.app"
BUNDLE_ID="local.appvolume"
URL="${APP_VOLUME_URL:-https://github.com/abd5514/app-volume/releases/latest/download}"

fail() { echo "Error: $*" >&2; exit 1; }

main() {
  local dir="${APP_VOLUME_DIR:-}" major minor work
  [ "$(uname -s)" = Darwin ] || fail "App Volume only runs on macOS."
  [ "$(uname -m)" = arm64 ] || fail "This download is for Apple silicon Macs. On an Intel Mac, build it from source with build.sh."
  IFS=. read -r major minor _ <<< "$(sw_vers -productVersion).0"
  [ "$major" -gt 14 ] || { [ "$major" -eq 14 ] && [ "$minor" -ge 4 ]; } || fail "App Volume needs macOS 14.4 or later."

  if [ -z "$dir" ]; then
    dir=/Applications
    [ -w "$dir" ] || dir="$HOME/Applications"
  fi
  mkdir -p "$dir"
  if [ -e "$dir/$APP" ]; then
    [ "$(defaults read "$dir/$APP/Contents/Info" CFBundleIdentifier 2>/dev/null)" = "$BUNDLE_ID" ] ||
      fail "$dir/$APP is a different app, so it was left alone."
  fi

  # macOS clears its temporary folder by itself, so nothing is deleted here.
  work="$(mktemp -d)"
  echo "Downloading App Volume..."
  curl -fsSL "$URL/App-Volume.zip" -o "$work/App-Volume.zip"
  curl -fsSL "$URL/App-Volume.zip.sha256" -o "$work/App-Volume.zip.sha256"
  (cd "$work" && shasum -a 256 -c App-Volume.zip.sha256 >/dev/null 2>&1) || fail "The download is damaged. Please try again."
  ditto -x -k "$work/App-Volume.zip" "$work/new"
  codesign --verify --strict "$work/new/$APP" || fail "The downloaded app is damaged. Please try again."

  if [ -z "${APP_VOLUME_DIR:-}" ] && pgrep -x AppVolume >/dev/null; then
    echo "Closing the running copy..."
    pkill -x AppVolume || true
    sleep 1
  fi

  # Set any old copy aside, and put it back if the new one can't be copied in.
  if [ -e "$dir/$APP" ]; then mv "$dir/$APP" "$work/old.app"; fi
  if ! ditto "$work/new/$APP" "$dir/$APP"; then
    if [ -e "$dir/$APP" ]; then mv "$dir/$APP" "$work/partial.app"; fi
    if [ -e "$work/old.app" ]; then mv "$work/old.app" "$dir/$APP"; fi
    fail "Couldn't copy the app into $dir."
  fi
  echo "Installed $dir/$APP"

  if [ -z "${APP_VOLUME_DIR:-}" ]; then
    open "$dir/$APP"
    echo "If macOS asks, allow App Volume to record system audio. It can't change volumes without it."
  fi
}

main "$@"
