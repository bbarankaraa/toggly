#!/bin/zsh
set -e
cd "$(dirname "$0")"

APP="build/Toggly.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -swift-version 5 -O -parse-as-library \
  -target arm64-apple-macos13.0 \
  Sources/**/*.swift \
  -o "$APP/Contents/MacOS/Toggly"

cp Assets/AppIcon.icns Assets/MenuBarIcon.png Assets/MenuBarIcon@2x.png "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Toggly</string>
  <key>CFBundleDisplayName</key><string>Toggly</string>
  <key>CFBundleIdentifier</key><string>local.toggly</string>
  <key>CFBundleExecutable</key><string>Toggly</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Çöp sepetini boşaltmak, koyu ve açık mod arasında geçmek ve açılışta başlayan uygulamaları yönetmek için kullanılır.</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Büyük ve kopya dosyaları bulmak için taranır.</string>
  <key>NSDesktopFolderUsageDescription</key>
  <string>Büyük ve kopya dosyaları bulmak için taranır.</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>Büyük ve kopya dosyaları bulmak için taranır.</string>
</dict>
</plist>
PLIST

IDENTITY=$(security find-identity -p codesigning | awk -F'"' '/Toggly Local Signing/ {split($0,a," "); print a[2]; exit}')
if [[ -n "$IDENTITY" ]]; then
  codesign --force --deep --sign "$IDENTITY" "$APP"
else
  echo "Uyarı: 'Toggly Local Signing' sertifikası bulunamadı, geçici imza kullanılıyor."
  codesign --force --deep --sign - "$APP"
fi
echo "Hazır: $APP"

if [[ "$1" == "install" ]]; then
  DEST="/Applications/Toggly.app"
  pkill -x Toggly 2>/dev/null && sleep 1 || true
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  codesign --verify --strict "$DEST" && echo "Kuruldu: $DEST"
  open "$DEST"
fi
