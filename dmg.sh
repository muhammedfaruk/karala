#!/bin/zsh
# Dağıtım için evrensel (Apple Silicon + Intel) dist/Karala.dmg üretir.
# İmza ad-hoc'tur: kişisel sertifika bilgisi dosyaya girmez, uygulama noter onaylı değildir.
set -e
cd "$(dirname "$0")"
xcodebuild -project Karala.xcodeproj -scheme Karala -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/dmg -quiet \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO build
KLASOR=$(mktemp -d)
trap 'rm -rf "$KLASOR"' EXIT
ditto build/dmg/Build/Products/Release/Karala.app "$KLASOR/Karala.app"
# Hata ayıklama sembolleri yerel klasör yollarını içerir.
strip -S "$KLASOR/Karala.app/Contents/MacOS/Karala"
codesign --force --options runtime --sign - "$KLASOR/Karala.app"
codesign --verify --strict "$KLASOR/Karala.app"
ln -s /Applications "$KLASOR/Applications"
mkdir -p dist
hdiutil create -volname Karala -srcfolder "$KLASOR" -format UDZO -ov -quiet dist/Karala.dmg
echo "Hazır: $PWD/dist/Karala.dmg"
