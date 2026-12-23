#!/usr/bin/env bash
#
# Static sanity checks for a built twoyi rootfs.7z.
# Usage: scripts/verify-rom.sh /path/to/rootfs.7z [extract-dir]

set -euo pipefail

ARCHIVE="${1:?usage: verify-rom.sh <rootfs.7z> [extract-dir]}"
[ -f "$ARCHIVE" ] || { echo "archive not found: $ARCHIVE" >&2; exit 1; }
TMP="${2:-$(mktemp -d)}"
rm -rf "$TMP"
mkdir -p "$TMP"

echo "[verify] testing archive integrity"
7z t "$ARCHIVE" >/dev/null

echo "[verify] extracting to $TMP"
7z x -y "$ARCHIVE" -o"$TMP" >/dev/null
ROOTFS="$TMP/rootfs"
[ -d "$ROOTFS" ] || { echo "missing top-level rootfs/" >&2; exit 1; }

fail=0
must_exist() {
    local p="$1"
    if [ ! -e "$ROOTFS/$p" ] && [ ! -L "$ROOTFS/$p" ]; then
        echo "FAIL missing rootfs/$p" >&2
        fail=1
    fi
}
must_not_exist() {
    local p="$1"
    if [ -e "$ROOTFS/$p" ] || [ -L "$ROOTFS/$p" ]; then
        echo "FAIL unexpectedly present rootfs/$p" >&2
        fail=1
    fi
}

# Boot / framework / user-essential payloads.
for p in \
    init init.rc init.zygote64.rc default.prop fstab.goldfish sepolicy rom.ini \
    sbin/ueventd sbin/watchdogd \
    system/build.prop \
    system/bin/app_process64 system/bin/linker64 system/bin/servicemanager \
    system/bin/surfaceflinger system/bin/logd system/bin/installd system/bin/vold \
    system/lib64/libc.so system/lib64/libart.so system/lib64/libandroid_runtime.so \
    system/framework/framework-res.apk system/framework/arm64/boot-framework.oat \
    system/priv-app/Settings/Settings.apk \
    system/priv-app/SystemUI/SystemUI.apk \
    system/priv-app/Launcher3/Launcher3.apk \
    system/priv-app/PackageInstaller/PackageInstaller.apk \
    system/app/LatinIME/LatinIME.apk \
    system/xbin/su system/bin/su \
    system/vendor/lib64/hw/android.hardware.graphics.composer@2.1-impl.so
do
    must_exist "$p"
done

# Slim must never contain these.
for p in system/app/GooglePinyin system/tts system/usr/hyphen-data; do
    must_not_exist "$p"
done

# Check symlinks were preserved as symlinks, not dereferenced into copies.
check_symlink() {
    local p="$1" target="$2"
    if [ ! -L "$ROOTFS/$p" ]; then
        echo "FAIL rootfs/$p is not a symlink" >&2
        fail=1
        return
    fi
    local actual
    actual="$(readlink "$ROOTFS/$p")"
    if [ "$actual" != "$target" ]; then
        echo "FAIL rootfs/$p -> $actual (expected $target)" >&2
        fail=1
    fi
}
check_symlink "vendor" "system/vendor"
check_symlink "etc" "system/etc"
check_symlink "sdcard" "storage/self/primary"
check_symlink "sbin/ueventd" "../init"
check_symlink "system/bin/su" "../xbin/su"
check_symlink "system/bin/app_process" "app_process64"

# Executables needed by init.
for p in init system/bin/app_process64 system/bin/linker64 system/bin/servicemanager \
         system/bin/surfaceflinger system/bin/logd system/xbin/su; do
    if [ ! -x "$ROOTFS/$p" ]; then
        echo "FAIL not executable: rootfs/$p" >&2
        fail=1
    fi
done

# init starts via ./init as the app uid and needs to be readable/executable by owner.
if [ ! -r "$ROOTFS/init" ]; then
    echo "FAIL rootfs/init not readable" >&2
    fail=1
fi

# rom.ini sanity.
if ! grep -q '^code=20261223000001$' "$ROOTFS/rom.ini"; then
    echo "FAIL rom.ini code is not the expected value" >&2
    fail=1
fi
if ! grep -q '^author=twoyi-community$' "$ROOTFS/rom.ini"; then
    echo "FAIL rom.ini author" >&2
    fail=1
fi

links="$(find "$ROOTFS" -type l | wc -l | tr -d ' ')"
files="$(find "$ROOTFS" -type f | wc -l | tr -d ' ')"
if [ "$links" -lt 200 ]; then
    echo "FAIL symlink count too low: $links" >&2
    fail=1
fi

# Top-level entries in archive should only be rootfs/ (plus rootfs/* files).
top="$(cd "$TMP" && find . -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | tr '\n' ' ')"
if [ "$top" != "rootfs " ]; then
    echo "FAIL unexpected top-level archive entries: $top" >&2
    fail=1
fi

size="$(du -sh "$ROOTFS" | awk '{print $1}')"
echo "[verify] files=$files symlinks=$links uncompressed=$size"
echo "[verify] rom.ini:"
sed 's/^/    /' "$ROOTFS/rom.ini"

if [ "$fail" -ne 0 ]; then
    echo "[verify] RESULT: FAILED" >&2
    exit 1
fi
echo "[verify] RESULT: OK"
