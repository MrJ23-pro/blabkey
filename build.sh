#!/bin/zsh
# Compile l'application. Pour la renommer, change seulement APP_NAME.
# Garde BUNDLE_ID stable une fois l'appli publiée : macOS y rattache réglages et autorisations.
set -euo pipefail
APP_NAME="${APP_NAME:-Blabkey}"
BUNDLE_ID="${BUNDLE_ID:-app.dictee-libre.desktop}"
VERSION="${VERSION:-0.2.1}"
# macOS rattache l'autorisation Accessibilité à la signature. Avec un certificat, elle survit
# aux nouvelles compilations ; avec la signature locale « - », elle est perdue à chaque fois.
# Pour publier : SIGN_ID="Developer ID Application: …"
if [[ -z "${SIGN_ID:-}" ]]; then
  SIGN_ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
  if [[ -z "$SIGN_ID" ]]; then
    SIGN_ID="-"
    echo "Attention : aucun certificat trouvé, l'autorisation Accessibilité sera à redonner." >&2
  fi
fi

cd "${0:A:h}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 Sources/{HotkeyMachine,Shortcuts,TextProcessor,SpeechRepair,RewriteCheck}.swift Tests/main.swift -o "$work/tests" & tests=$!
swiftc -swift-version 5 ${=OPT:--O} -target arm64-apple-macos26.0 Sources/*.swift -o "$work/app" & app=$!
wait $tests; wait $app
"$work/tests"

bundle="$work/$APP_NAME.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$work/app" "$bundle/Contents/MacOS/$APP_NAME"
cp Resources/logo/* "$bundle/Contents/Resources/"
plist="$bundle/Contents/Info.plist"
plutil -create xml1 "$plist"
set_key() { plutil -insert "$1" "-$2" "$3" "$plist"; }
set_key CFBundleName string "$APP_NAME"
set_key CFBundleDisplayName string "$APP_NAME"
set_key CFBundleExecutable string "$APP_NAME"
set_key CFBundleIdentifier string "$BUNDLE_ID"
set_key CFBundleIconFile string AppIcon
set_key CFBundlePackageType string APPL
set_key CFBundleShortVersionString string "$VERSION"
set_key CFBundleVersion string "$VERSION"
set_key CFBundleDevelopmentRegion string fr
set_key LSMinimumSystemVersion string 26.0
set_key LSUIElement bool true
set_key NSMicrophoneUsageDescription string "$APP_NAME écoute ta voix pendant que tu dictes. Le son reste sur ce Mac."
codesign --force --options runtime --entitlements Resources/App.entitlements --sign "$SIGN_ID" "$bundle"
codesign --verify --strict "$bundle"
OUT="${OUT:-build}"
mkdir -p "$OUT"
rm -rf "$OUT/$APP_NAME.app"
mv "$bundle" "$OUT/"
echo "Prêt : $OUT/$APP_NAME.app"
