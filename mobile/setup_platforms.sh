#!/usr/bin/env bash
# Generates the android/ and ios/ folders (not stored in this repo) and allows plain HTTP to your
# local development server. Run once from the mobile/ folder:  bash setup_platforms.sh
set -euo pipefail
cd "$(dirname "$0")"

flutter create --org my.edu.iium --project-name moontime --platforms=android,ios .

MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q "android.permission.INTERNET" "$MANIFEST"; then
  perl -0pi -e 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$MANIFEST"
fi
if ! grep -q "usesCleartextTraffic" "$MANIFEST"; then
  # Development only: lets the app call http://10.0.2.2:8000. Use HTTPS in production.
  perl -0pi -e 's#<application#<application android:usesCleartextTraffic="true"#' "$MANIFEST"
fi

PLIST=ios/Runner/Info.plist
if [ -f "$PLIST" ] && ! grep -q NSAppTransportSecurity "$PLIST"; then
  # Development only: allow HTTP to a local server on iOS.
  perl -0pi -e 's#<dict>#<dict>\n\t<key>NSAppTransportSecurity</key>\n\t<dict><key>NSAllowsArbitraryLoads</key><true/></dict>#' "$PLIST"
fi

flutter pub get
echo "Done. Start the backend, then: flutter run"
