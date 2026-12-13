#!/bin/bash
# 手工组装 rootless deb：Theos 只负责编译，这里精确控制每个文件的位置。
set -u

ROOT="$(pwd)"
STAGE="$ROOT/final_stage"
JB="$STAGE/var/jb"
DLIB_DIR="$JB/Library/MobileSubstrate/DynamicLibraries"
BUNDLE_DIR="$JB/Library/PreferenceBundles"
LOADER_DIR="$JB/Library/PreferenceLoader/Preferences"

rm -rf "$STAGE"
mkdir -p "$DLIB_DIR" "$BUNDLE_DIR" "$LOADER_DIR" "$STAGE/DEBIAN"

check_arch () {
  local f="$1" label="$2"
  echo "=== $label 架构 ==="
  lipo -info "$f" 2>&1 | while IFS= read -r line; do echo "::notice::[ARCH] $line"; done
  if ! lipo -info "$f" 2>/dev/null | grep -q "arm64e"; then
    echo "::error::$label missing arm64e slice — A14 SpringBoard/设置 不会加载。"
    exit 1
  fi
}

# 1) 两个 tweak
for T in HalFiPadSB HalFiPadUI; do
  DYLIB="$ROOT/.theos/obj/debug/$T.dylib"
  if [ ! -f "$DYLIB" ]; then echo "::error::missing dylib: $DYLIB"; exit 1; fi
  check_arch "$DYLIB" "$T.dylib"
  cp "$DYLIB" "$DLIB_DIR/" || exit 1
  cp "$ROOT/$T.plist" "$DLIB_DIR/" || exit 1
done

# 2) 设置面板 bundle
BUNDLE="$ROOT/.theos/obj/debug/HalFiPadPrefs.bundle"
if [ ! -d "$BUNDLE" ]; then echo "::error::missing bundle: $BUNDLE"; exit 1; fi
EXE="$BUNDLE/HalFiPadPrefs"
if [ ! -f "$EXE" ]; then echo "::error::missing bundle executable: $EXE"; exit 1; fi
check_arch "$EXE" "HalFiPadPrefs.bundle"
cp -R "$BUNDLE" "$BUNDLE_DIR/" || exit 1

# 3) PreferenceLoader 入口（由 prefs Makefile internal-stage 产出，或直接用源码 entry.plist）
if [ -f "$STAGE/var/jb/Library/PreferenceLoader/Preferences/HalFiPadPrefs.plist" ]; then
  cp "$STAGE/var/jb/Library/PreferenceLoader/Preferences/HalFiPadPrefs.plist" "$LOADER_DIR/" || exit 1
elif [ -f "$ROOT/HalFiPadPrefs/entry.plist" ]; then
  cp "$ROOT/HalFiPadPrefs/entry.plist" "$LOADER_DIR/HalFiPadPrefs.plist" || exit 1
else
  echo "::error::missing PreferenceLoader entry"; exit 1
fi

# 4) control
cp "$ROOT/control" "$STAGE/DEBIAN/control" || exit 1
printf '\n' >> "$STAGE/DEBIAN/control"

# 5) 权限
chmod 0755 "$DLIB_DIR/HalFiPadSB.dylib" "$DLIB_DIR/HalFiPadUI.dylib"
chmod 0755 "$BUNDLE_DIR/HalFiPadPrefs.bundle/HalFiPadPrefs"

# 6) 打包
cd "$STAGE"
dpkg-deb -Zgzip -b . "$ROOT/HalFiPad.deb" || exit 1
echo "DEB: $ROOT/HalFiPad.deb ($(stat -f%z "$ROOT/HalFiPad.deb" 2>/dev/null || stat -c%s "$ROOT/HalFiPad.deb") bytes)"
