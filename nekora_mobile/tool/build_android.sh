#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Generate a fresh Android harness, not the inherited Fluxer Gradle flavors.
if [ ! -d android ]; then
  temp="$(mktemp -d)"
  trap 'rm -rf "$temp"' EXIT
  flutter create --platforms=android --org app.nekora --project-name nekora_mobile --no-pub "$temp"
  cp -a "$temp/android" ./android
fi
python3 - <<'PY'
from pathlib import Path
p = Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text()
s = s.replace('android:label="nekora_mobile"', 'android:label="Nekora Social"')
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET" />\n    <application', 1)
if 'android:usesCleartextTraffic' not in s:
    s = s.replace('<application', '<application android:usesCleartextTraffic="false" android:allowBackup="false"', 1)
p.write_text(s)
PY
flutter pub get
flutter test
# Debug is intentional: installable test build, not a permanent production signature.
flutter build apk --debug --dart-define="NEKORA_URL=${NEKORA_URL:-}"
