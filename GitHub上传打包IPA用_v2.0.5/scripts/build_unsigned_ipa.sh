#!/usr/bin/env bash
set -euo pipefail

# Build unsigned iOS IPA ready for 全能签 / AltStore / TrollStore on macOS
flutter pub get
flutter build ios --release --no-codesign

rm -rf build/ipa
mkdir -p build/ipa/Payload
cp -r build/ios/iphoneos/Runner.app build/ipa/Payload/
(cd build/ipa && zip -r -9 TangoInnos_OTA_v2.0.3_unsigned.ipa Payload)

echo "Done: build/ipa/TangoInnos_OTA_v2.0.3_unsigned.ipa"
