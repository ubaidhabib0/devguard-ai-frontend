#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -d android ]]; then
  echo "Platform runners already exist. Run flutter pub get."
  exit 1
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
flutter create --no-pub --project-name ubix_devguard_ai --org com.ubix --platforms android,ios,windows,macos,linux "$tmp"
for platform in android ios windows macos linux; do
  cp -R "$tmp/$platform" .
done
if [[ -f "$tmp/.metadata" ]]; then cp "$tmp/.metadata" .; fi
python configure_platforms.py
flutter pub get --enforce-lockfile
