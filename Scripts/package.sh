#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Support/Info.plist)"

OUT="dist"
rm -rf "$OUT"
mkdir -p "$OUT"

for ARCH in arm64 x86_64; do
  DERIVED="build-$ARCH"
  rm -rf "$DERIVED"

  echo "==> 构建 $ARCH"
  xcodebuild -project TabCraft.xcodeproj \
    -scheme TabCraft \
    -configuration Release \
    -derivedDataPath "$DERIVED" \
    ARCHS="$ARCH" \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=YES \
    CODE_SIGNING_ALLOWED=YES \
    build | grep -E "error:|BUILD (SUCCEEDED|FAILED)"

  APP="$OUT/TabCraft.app"
  rm -rf "$APP"
  ditto "$DERIVED/Build/Products/Release/TabCraft.app" "$APP"

  # 与本地构建保持同一套稳定签名，更新安装后无需重新授权。
  codesign --force --sign - \
    --identifier com.izbagk.tabcraft \
    --requirements '=designated => identifier "com.izbagk.tabcraft"' \
    "$APP"
  codesign --verify --deep --strict "$APP"

  lipo -info "$APP/Contents/MacOS/TabCraft"

  ZIP="$OUT/TabCraft-$VERSION-macOS-$ARCH.zip"
  rm -f "$ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
  shasum -a 256 "$ZIP"

  # 打包 dmg：App + 「应用程序」快捷方式，挂载后直接拖入即可安装。
  STAGE="$OUT/dmg-stage"
  rm -rf "$STAGE"
  mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/TabCraft.app"
  ln -s /Applications "$STAGE/Applications"
  DMG="$OUT/TabCraft-$VERSION-macOS-$ARCH.dmg"
  rm -f "$DMG"
  hdiutil create -volname "TabCraft" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
  shasum -a 256 "$DMG"
  rm -rf "$STAGE"

  rm -rf "$APP" "$DERIVED"
done

echo "==> 安装包已输出到 $OUT"
ls -lh "$OUT"
