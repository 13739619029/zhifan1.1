#!/usr/bin/env bash
# 不用 Gradle 打包 APK：直接调用 Android SDK 里的 aapt2 / javac / d8 / apksigner。
#
# 为什么不走 Gradle：Gradle 首次构建要从 Maven 拉 AGP 等一批依赖，
# 在 CI 上经常因为网络抖动整包失败（我们遇到过：DefaultExternalResourceArtifactResolver 下载失败）。
# 这个脚本只用构建机自带的 SDK 工具，**零网络下载**，几秒出包。
set -euo pipefail

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "$SDK" ] || [ ! -d "$SDK" ]; then
  echo "ERROR: 找不到 Android SDK（ANDROID_HOME / ANDROID_SDK_ROOT 都为空）" >&2
  exit 1
fi

pick_from() {
  # 优先用稳定版本（aapt2/d8 的行为在 beta 工具链上可能变），找不到再回退到最新的
  dir="$1"; shift
  for want in "$@"; do
    if [ -d "$dir/$want" ]; then echo "$want"; return 0; fi
  done
  # shellcheck disable=SC2012
  ls "$dir" 2>/dev/null | sort -V | tail -1
}

BT_NAME="$(pick_from "$SDK/build-tools" 34.0.0 35.0.0 33.0.2)"
PLAT_NAME="$(pick_from "$SDK/platforms" android-34 android-35 android-33)"
if [ -z "$BT_NAME" ] || [ -z "$PLAT_NAME" ]; then
  echo "ERROR: SDK 里没有 build-tools 或 platforms" >&2
  exit 1
fi

BT="$SDK/build-tools/$BT_NAME"
PLATFORM="$SDK/platforms/$PLAT_NAME/android.jar"
echo "build-tools : $BT_NAME"
echo "platform    : $PLAT_NAME"

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/app"
OUT="$ROOT/.build"
MANIFEST="$APP/src/main/AndroidManifest.xml"
RES="$APP/src/main/res"
ASSETS="$APP/src/main/assets"
JAVA_SRC="$APP/src/main/java"

rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/obj" "$OUT/dex"

echo "==> 1/6 编译资源"
"$BT/aapt2" compile --dir "$RES" -o "$OUT/res.zip"

echo "==> 2/6 链接资源与清单"
# 注意：编译产物必须作为【位置参数】传入（基础资源表）。
# 用 -R 传会被当成 overlay，overlay 只能覆盖已有资源、不能新增，
# 于是会报 "resource string/app_name 不会覆盖现有资源"。
"$BT/aapt2" link \
  -o "$OUT/app-unsigned.apk" \
  -I "$PLATFORM" \
  --manifest "$MANIFEST" \
  -A "$ASSETS" \
  --java "$OUT/gen" \
  --min-sdk-version 24 \
  --target-sdk-version 34 \
  --version-code 1 \
  --version-name "1.0" \
  "$OUT/res.zip"

echo "==> 3/6 编译 Java"
# 不吞掉编译错误：javac 非零退出就让整个脚本失败，避免打出空壳 APK
javac -source 8 -target 8 -encoding UTF-8 -classpath "$PLATFORM" \
  -d "$OUT/obj" $(find "$JAVA_SRC" -name '*.java')

echo "==> 4/6 转 Dex"
"$BT/d8" --lib "$PLATFORM" --min-api 24 --output "$OUT/dex" \
  $(find "$OUT/obj" -name '*.class')

echo "==> 5/6 组装并对齐"
cp "$OUT/app-unsigned.apk" "$OUT/app-withdex.apk"
# 用 python3 把 classes.dex 写进 APK（不依赖 zip 命令是否安装）
python3 - "$OUT/app-withdex.apk" "$OUT/dex/classes.dex" <<'PY'
import os, shutil, sys, zipfile
apk, dex = sys.argv[1], sys.argv[2]
tmp = apk + ".tmp"
shutil.copyfile(apk, tmp)
with zipfile.ZipFile(tmp, "a", zipfile.ZIP_DEFLATED) as z:
    z.write(dex, "classes.dex")
os.replace(tmp, apk)
PY
"$BT/zipalign" -f -p 4 "$OUT/app-withdex.apk" "$OUT/app-aligned.apk"

echo "==> 6/6 签名（debug keystore，仅用于安装测试）"
keytool -genkeypair \
  -keystore "$OUT/debug.keystore" \
  -storepass android -keypass android \
  -alias androiddebugkey \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1 || true

"$BT/apksigner" sign \
  --ks "$OUT/debug.keystore" \
  --ks-pass pass:android --key-pass pass:android \
  --ks-key-alias androiddebugkey \
  --out "$OUT/app-debug.apk" \
  "$OUT/app-aligned.apk"

"$BT/apksigner" verify "$OUT/app-debug.apk"
echo "==> 完成"
ls -lh "$OUT/app-debug.apk"
