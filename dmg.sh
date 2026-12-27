#!/bin/zsh
# Crée le DMG à publier : dist/Blabkey-<version>.dmg
# Signature locale « - » par défaut, pour que l'adresse e-mail du certificat du Mac n'y figure pas.
# Avec un compte Apple Developer payant : SIGN_ID="Developer ID Application: …" ./dmg.sh, puis notarisation.
set -euo pipefail
cd "${0:A:h}"
APP_NAME="${APP_NAME:-Blabkey}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir "$work/dmg"
APP_NAME="$APP_NAME" SIGN_ID="${SIGN_ID:--}" OUT="$work/dmg" ./build.sh
app="$work/dmg/$APP_NAME.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
xattr -cr "$app"

# Rien de personnel ne doit partir avec l'appli.
for word in "/Users/" "$(id -un)" "Apple Development" "@gmail" "@icloud"; do
  if grep -rqaF -- "$word" "$app"; then echo "Arrêt : « $word » trouvé dans l'appli." >&2; exit 1; fi
done

ln -s /Applications "$work/dmg/Applications"
sed "s/@APP@/$APP_NAME/g" Resources/ouvrir.txt > "$work/dmg/Comment ouvrir $APP_NAME.txt"
mkdir -p dist
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$work/dmg" -fs HFS+ -format UDZO -ov "dist/$APP_NAME-$version.dmg"
hdiutil verify -quiet "dist/$APP_NAME-$version.dmg"
echo "Prêt : dist/$APP_NAME-$version.dmg"
