#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Generate a fresh Android harness, not the inherited Fluxer Gradle flavors.
if [ ! -d android ]; then
  temp="$(mktemp -d)"
  trap 'rm -rf "$temp"' EXIT
  flutter create --platforms=android --org app.nekora --project-name nekora_mobile --no-pub "$temp"
  cp -a "$temp/android" ./android
  cp "$temp/.metadata" .metadata
fi
python3 - <<'PY'
from pathlib import Path
p = Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text()
s = s.replace('android:label="nekora_mobile"', 'android:label="Nekora Social"')
for permission in ('android.permission.INTERNET','android.permission.RECORD_AUDIO','android.permission.POST_NOTIFICATIONS'):
    if permission not in s:
        s = s.replace('<application', '<uses-permission android:name="'+permission+'" />\n    <application', 1)
if 'android:usesCleartextTraffic' not in s:
    s = s.replace('<application', '<application android:usesCleartextTraffic="false" android:allowBackup="false"', 1)
p.write_text(s)
PY
cp tool/MainActivity.kt android/app/src/main/kotlin/app/nekora/nekora_mobile/MainActivity.kt
for icon in android/app/src/main/res/mipmap-*/ic_launcher.png; do [ ! -f "$icon" ] || cp tool/nekora-icon.png "$icon"; done
flutter pub get
# AGP 9 rejects the deprecated default ProGuard filename in older WebView plugins.
# Compatibility only: use R8's supported optimized default configuration.
python3 - <<'PYBUILD'
import json
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
cfg=Path('.dart_tool/package_config.json').resolve()
for package in json.loads(cfg.read_text())['packages']:
    if package['name'] == 'flutter_inappwebview_android':
        root=Path(unquote(urlparse(urljoin(cfg.as_uri(),package['rootUri'])).path))
        for f in (root/'android/build.gradle',root/'android/build.gradle.kts'):
            if f.is_file():
                text=f.read_text()
                fixed=text.replace("getDefaultProguardFile('proguard-android.txt')","getDefaultProguardFile('proguard-android-optimize.txt')").replace('getDefaultProguardFile("proguard-android.txt")','getDefaultProguardFile("proguard-android-optimize.txt")')
                if fixed!=text:
                    f.write_text(fixed)
                    print('Compatible Gradle defaults:',f.name)
PYBUILD
flutter analyze --no-fatal-warnings --no-fatal-infos
flutter test
# Debug is intentional: installable test build, not a permanent production signature.
flutter build apk --debug --dart-define="NEKORA_URL=${NEKORA_URL:-}"
