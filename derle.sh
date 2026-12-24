#!/bin/zsh
# Uygulamayı derler, imzalar ve ./dist/Karala.app olarak bırakır.
set -e
cd "$(dirname "$0")"
xcodebuild -project Karala.xcodeproj -scheme Karala -configuration Release \
  -derivedDataPath build -quiet build
mkdir -p dist && rm -rf dist/Karala.app
ditto build/Build/Products/Release/Karala.app dist/Karala.app
# Sabit bir sertifikayla imzalamak, ekran kaydı izninin her derlemede sıfırlanmasını önler.
KIMLIK=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --options runtime --timestamp=none --sign "${KIMLIK:--}" dist/Karala.app
codesign --verify --strict dist/Karala.app
echo "Hazır: $PWD/dist/Karala.app"
