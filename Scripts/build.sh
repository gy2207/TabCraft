#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
xcodebuild -project TabCraft.xcodeproj \
  -scheme TabCraft \
  -configuration Debug \
  -derivedDataPath build \
  build

rm -rf build/TabCraft.app
ditto build/Build/Products/Debug/TabCraft.app build/TabCraft.app

# 使用稳定的 designated requirement 重新签名：默认 ad-hoc 签名只绑定 cdhash，
# 每次重新编译都会让已授予的辅助功能/屏幕录制权限失效；改为仅按 bundle id 判定后，
# 重新编译不需要重新授权。
codesign --force --sign - \
  --identifier com.guoyu.windowswitcher \
  --requirements '=designated => identifier "com.guoyu.windowswitcher"' \
  build/TabCraft.app

echo "Built: $(pwd)/build/TabCraft.app"
