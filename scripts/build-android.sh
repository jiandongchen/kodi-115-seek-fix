#!/usr/bin/env bash
# Build a patched Kodi for Android (release), following docs/README.Android.md of the pinned tag.
#
# Usage: scripts/build-android.sh <work dir>
# Env:   ANDROID_HOME (SDK with ndk;$NDK_VERSION), JAVA_HOME (JDK 17),
#        KODI_ANDROID_STORE_FILE / _STORE_PASSWORD / _KEY_ALIAS / _KEY_PASSWORD (signing key),
#        KODI_TAG, KODI_ABI_HOST, KODI_APP_PACKAGE (optional overrides)
set -euo pipefail

WORK=$(mkdir -p "${1:?usage: build-android.sh <work dir>}" && cd "$1" && pwd)
REPO=$(cd "$(dirname "$0")/.." && pwd)
TAG=${KODI_TAG:-21.3-Omega}
HOST=${KODI_ABI_HOST:-arm-linux-androideabi}          # armeabi-v7a
APP_PACKAGE=${KODI_APP_PACKAGE:-org.xbmc.kodi115}      # installs side by side with org.xbmc.kodi
NDK_VERSION=${NDK_VERSION:-21.4.7075529}               # r21e, what Kodi's CI uses for Omega
JOBS=$(nproc)

SRC=$WORK/xbmc
TARBALLS=$WORK/tarballs
PREFIX=$WORK/depends
BUILD_DIR=$WORK/build
LOGS=$WORK/logs
mkdir -p "$TARBALLS" "$LOGS"

: "${ANDROID_HOME:?set ANDROID_HOME}"
: "${JAVA_HOME:?set JAVA_HOME to JDK 17}"
: "${KODI_ANDROID_STORE_FILE:?set the signing keystore}"
NDK=$ANDROID_HOME/ndk/$NDK_VERSION
[ -d "$NDK" ] || { echo "missing NDK $NDK" >&2; exit 1; }
export ANDROID_SDK_ROOT=$ANDROID_HOME
unset CC CXX CFLAGS CXXFLAGS CPPFLAGS LDFLAGS PKG_CONFIG_PATH

run() {
  local name=$1 t0=$SECONDS
  shift
  echo "::group::$name"
  if ! "$@" > "$LOGS/$name.log" 2>&1; then
    echo "::endgroup::"
    echo "::error::$name failed after $((SECONDS - t0))s"
    tail -60 "$LOGS/$name.log" >&2
    exit 1
  fi
  echo "$name done in $((SECONDS - t0))s"
  echo "::endgroup::"
}

clone() {
  rm -rf "$SRC"
  git -c advice.detachedHead=false clone --depth 1 --branch "$TAG" https://github.com/xbmc/xbmc.git "$SRC"
  local p
  for p in "$REPO"/patches/*.patch; do
    [ -e "$p" ] || continue
    echo "applying $(basename "$p")"
    git -C "$SRC" apply --verbose "$p"
  done
  git -C "$SRC" diff --stat
}

configure_depends() (
  cd "$SRC/tools/depends"
  ./bootstrap
  ./configure --with-tarballs="$TARBALLS" --host="$HOST" --with-sdk-path="$ANDROID_HOME" \
    --with-ndk-path="$NDK" --prefix="$PREFIX" --enable-debug=no
)

# Gradle's wrapper gives up after a 10 s timeout; fetch the distribution with retries first.
fetch_gradle() {
  local props url name dir
  props=$SRC/tools/android/packaging/gradle/wrapper/gradle-wrapper.properties
  url=$(sed -n 's/^distributionUrl=//p' "$props" | sed 's/\\:/:/g')
  name=$(basename "$url" .zip)
  dir=$HOME/.gradle/wrapper/dists/$name/$(python3 -c '
import hashlib, sys
n, d, o = int(hashlib.md5(sys.argv[1].encode()).hexdigest(), 16), "0123456789abcdefghijklmnopqrstuvwxyz", ""
while n:
    n, r = divmod(n, 36); o = d[r] + o
print(o)' "$url")
  [ -s "$dir/$name.zip" ] && return
  mkdir -p "$dir"
  curl -fsSL --retry 10 --retry-connrefused --connect-timeout 15 -o "$dir/$name.zip.part" "$url"
  mv "$dir/$name.zip.part" "$dir/$name.zip"
}

run clone clone
run configure configure_depends
run depends make -C "$SRC/tools/depends" -j"$JOBS"
# The official Android APK ships this binary add-on.
run binary-addons make -C "$SRC/tools/depends/target/binary-addons" -j"$JOBS" ADDONS="peripheral.joystick"
run cmake make -C "$SRC/tools/depends/target/cmakebuildsys" BUILD_DIR="$BUILD_DIR" \
  CMAKE_EXTRA_ARGUMENTS="-DAPP_PACKAGE=$APP_PACKAGE"
run kodi make -C "$BUILD_DIR" -j"$JOBS"
run gradle fetch_gradle
run apk make -C "$BUILD_DIR" apk
ls -l "$SRC"/kodiapp-*-release.apk
