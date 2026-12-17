#!/usr/bin/env bash
# 在 macOS + Xcode 上打未签名 IPA
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -project Selene.xcodeproj -target Selene \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build

APP="$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' | head -1)"
test -n "$APP"
rm -rf Payload selene-unsigned.ipa
mkdir -p Payload
cp -R "$APP" Payload/
zip -qr selene-unsigned.ipa Payload
echo "done: selene-unsigned.ipa（未签名，需要 AltStore / Sideloadly / SideStore 重签后装）"
