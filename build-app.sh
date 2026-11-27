#!/bin/bash
# Build NotchPeek.app (no Xcode project needed, just the Swift toolchain / Xcode Command Line Tools)
set -euo pipefail
cd "$(dirname "$0")"

# Stop any running instance (e.g. one whose notch is turned off) so `open` always launches the new build.
pkill -x NotchPeek 2>/dev/null || true
pkill -x NotchQuota 2>/dev/null || true   # old name from before the rename to NotchPeek
defaults delete id.web.nanio.notchpeek notchHidden 2>/dev/null || true

swift build -c release
BIN="$(swift build -c release --show-bin-path)/NotchPeek"

APP="NotchPeek.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/NotchPeek"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>NotchPeek</string>
    <key>CFBundleIdentifier</key><string>id.web.nanio.notchpeek</string>
    <key>CFBundleExecutable</key><string>NotchPeek</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>10</string>
    <key>CFBundleShortVersionString</key><string>0.5.1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <!-- Uptime Kuma is read over plain http on localhost (SSH tunnel) -->
    <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>id</string></array>
    <key>NSCalendarsFullAccessUsageDescription</key><string>NotchPeek shows your next meetings in the notch.</string>
    <key>NSCalendarsUsageDescription</key><string>NotchPeek shows your next meetings in the notch.</string>
    <key>NSRemindersFullAccessUsageDescription</key><string>NotchPeek shows your reminders in the notch.</string>
    <key>NSRemindersUsageDescription</key><string>NotchPeek shows your reminders in the notch.</string>
    <key>NSAppleEventsUsageDescription</key><string>NotchPeek opens the right iTerm2 tab when you press "Open terminal".</string>
</dict>
</plist>
EOF

# Indonesian translation of the macOS permission dialog texts
mkdir -p "$APP/Contents/Resources/id.lproj" "$APP/Contents/Resources/en.lproj"
cat > "$APP/Contents/Resources/id.lproj/InfoPlist.strings" <<'EOF'
"NSCalendarsFullAccessUsageDescription" = "NotchPeek menampilkan meeting berikutnya di notch.";
"NSCalendarsUsageDescription" = "NotchPeek menampilkan meeting berikutnya di notch.";
"NSRemindersFullAccessUsageDescription" = "NotchPeek menampilkan pengingat Anda di notch.";
"NSRemindersUsageDescription" = "NotchPeek menampilkan pengingat Anda di notch.";
"NSAppleEventsUsageDescription" = "NotchPeek membuka tab iTerm2 yang tepat saat Anda menekan \"Buka terminal\".";
EOF
: > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"

# Ad-hoc signing so it can run locally
# Ad-hoc signature with a fixed "designated requirement" (based on the bundle id, not the code hash),
# so the macOS Calendar/Reminders permissions aren't lost every time the app is rebuilt.
codesign --force --sign - --identifier id.web.nanio.notchpeek \
    -r='designated => identifier "id.web.nanio.notchpeek"' "$APP"
echo "Selesai: $(pwd)/$APP  ->  open $APP"
