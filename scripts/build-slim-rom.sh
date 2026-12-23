#!/usr/bin/env bash
#
# Build a debloated twoyi custom ROM (rootfs.7z) from the official Android 8.1
# rootfs shipped in twoyi 0.5.4.
#
# IMPORTANT: twoyi 0.5.4's loader/init and its ROM are Android 8.1 (SDK 27)
# specific. This script does NOT upgrade the guest Android version.
#
# Usage:
#   scripts/build-slim-rom.sh --input /path/to/official/rootfs.7z \
#       [--variant slim|ultra] [--output /path/to/rootfs.7z] [--work /path/to/workdir]
#
# Variants:
#   slim  - removes GooglePinyin, Pico TTS data, non-CJK/emoji fonts, most
#           ringtones/alarms/notifications, hyphenation data. Keeps WebView,
#           AOSP LatinIME (default keyboard), all binaries/libs/framework.
#   ultra - slim + removes Android System WebView and Bluetooth app.
#
# The script extracts the official archive fresh on Linux so that every
# symlink in the rootfs is preserved, applies only data/app removals, bumps
# rom.ini, and repacks with 7z (-snl keeps symlinks as symlinks).

set -euo pipefail

VARIANT="slim"
INPUT=""
OUTPUT=""
WORK=""

die() { echo "error: $*" >&2; exit 1; }
log() { echo "[build-slim-rom] $*"; }

usage() {
    sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --variant) VARIANT="${2:-}"; shift 2 ;;
        --input)   INPUT="${2:-}"; shift 2 ;;
        --output)  OUTPUT="${2:-}"; shift 2 ;;
        --work)    WORK="${2:-}"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

[ "$VARIANT" = "slim" ] || [ "$VARIANT" = "ultra" ] || die "--variant must be slim or ultra"
[ -n "$INPUT" ] || die "--input is required"
[ -f "$INPUT" ] || die "input archive not found: $INPUT"
command -v 7z >/dev/null 2>&1 || die "7z is required (apt install p7zip-full)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
if [ -z "$OUTPUT" ]; then
    if [ "$VARIANT" = "ultra" ]; then
        OUTPUT="$REPO_DIR/dist/rootfs-ultra.7z"
    else
        OUTPUT="$REPO_DIR/dist/rootfs.7z"
    fi
fi
if [ -z "$WORK" ]; then
    WORK="${TMPDIR:-/tmp}/twoyi-slim-rom-$VARIANT"
fi

mkdir -p "$(dirname "$OUTPUT")"
OUTPUT="$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")"

log "variant=$VARIANT"
log "input=$INPUT"
log "output=$OUTPUT"
log "work=$WORK"

rm -rf "$WORK"
mkdir -p "$WORK"
cd "$WORK"

log "extracting official rootfs (as Linux user, preserving symlinks)"
7z x -y "$INPUT" -o"$WORK" >/dev/null

ROOTFS="$WORK/rootfs"
[ -d "$ROOTFS" ] || die "archive did not contain top-level rootfs/"

for required in \
    init \
    init.rc \
    default.prop \
    rom.ini \
    sepolicy \
    system/build.prop \
    system/bin/app_process64 \
    system/bin/linker64 \
    system/lib64/libart.so \
    system/lib64/libc.so \
    system/framework/framework-res.apk \
    system/framework/arm64/boot-framework.oat \
    system/priv-app/Settings/Settings.apk \
    system/priv-app/SystemUI/SystemUI.apk \
    system/priv-app/Launcher3/Launcher3.apk \
    system/app/LatinIME/LatinIME.apk \
    system/xbin/su \
    system/bin/su
do
    [ -e "$ROOTFS/$required" ] || die "missing boot/user-critical file: rootfs/$required"
done

SIZE_BEFORE="$(du -sm "$ROOTFS" | awk '{print $1}')"
log "uncompressed rootfs before: ${SIZE_BEFORE} MiB"

# Record exactly what was removed (relative to rootfs/).
REMOVED_LIST="$WORK/removed-files.txt"
: > "$REMOVED_LIST"
record_removed() {
    local path="$1"
    if [ -e "$ROOTFS/$path" ] || [ -L "$ROOTFS/$path" ]; then
        printf '%s\n' "$path" >> "$REMOVED_LIST"
        rm -rf "${ROOTFS:?}/$path"
    fi
}

# --- Common slim removals -------------------------------------------------
# 1) Secondary IME: AOSP LatinIME remains the default keyboard.
record_removed "system/app/GooglePinyin"

# 2) Pico TTS voice data (no TTS engine is bundled in this rootfs).
record_removed "system/tts"

# 3) Hyphenation dictionaries (optional; layout falls back to no hyphenation).
record_removed "system/usr/hyphen-data"

# 4) Fonts: keep Roboto + other Latin core, Noto CJK, Noto emoji, Noto symbols
#    and Noto Serif. Drop script fallback fonts for languages not targeted by
#    this slim build. fonts.xml is intentionally left unchanged: Android's
#    Typeface loader skips missing font files while loading fallback families.
find "$ROOTFS/system/fonts" -maxdepth 1 -type f \
    \( -name 'Noto*.ttf' -o -name 'Noto*.otf' -o -name 'Noto*.ttc' \) \
    ! -name 'NotoColorEmoji.ttf' \
    ! -name 'NotoSerif-*' \
    ! -name 'NotoSansCJK-*' \
    ! -name 'NotoSansSymbols-*' \
    | sort | while IFS= read -r f; do
        rel="${f#"$ROOTFS/"}"
        printf '%s\n' "$rel" >> "$REMOVED_LIST"
        rm -f "$f"
    done

# 5) Audio: keep the three sounds referenced by system/build.prop and the UI
#    click/lock sounds; drop the rest of ringtones/alarms/notifications.
record_keep_audio() {
    local dir="$1" keep="$2"
    find "$ROOTFS/system/media/audio/$dir" -maxdepth 1 -type f ! -name "$keep" \
        | sort | while IFS= read -r f; do
            rel="${f#"$ROOTFS/"}"
            printf '%s\n' "$rel" >> "$REMOVED_LIST"
            rm -f "$f"
        done
}
record_keep_audio "ringtones" "Ring_Synth_04.ogg"
record_keep_audio "notifications" "pixiedust.ogg"
record_keep_audio "alarms" "Alarm_Classic.ogg"

# --- Ultra-only removals --------------------------------------------------
if [ "$VARIANT" = "ultra" ]; then
    # System WebView (~72 MiB). Apps that do not embed WebView keep working;
    # apps that require WebView will report a missing WebView provider.
    record_removed "system/app/webview"
    record_removed "system/etc/permissions/android.software.webview.xml"
    # Bluetooth is disabled by config.disable_bluetooth=true in the official ROM.
    record_removed "system/app/Bluetooth"
fi

SIZE_AFTER="$(du -sm "$ROOTFS" | awk '{print $1}')"
log "uncompressed rootfs after:  ${SIZE_AFTER} MiB"

# --- ROM metadata ---------------------------------------------------------
if [ "$VARIANT" = "ultra" ]; then
    ROM_VERSION="1.1.0-ultra-8.1.0"
    ROM_DESC="Twoyi slim rootfs (ultra: no WebView/Bluetooth, Android 8.1.0 base)"
else
    ROM_VERSION="1.1.0-slim-8.1.0"
    ROM_DESC="Twoyi slim rootfs (slim, WebView kept, Android 8.1.0 base)"
fi
# code must be greater than the official 20220321182552 so the host app
# treats the bundled ROM as an upgrade.
cat > "$ROOTFS/rom.ini" <<EOF
author=twoyi-community
code=20261223000001
version=$ROM_VERSION
desc=$ROM_DESC
md5=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
EOF
chmod 0644 "$ROOTFS/rom.ini"

# Sanity: no removed file should still exist, and all critical files must exist.
while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    [ ! -e "$ROOTFS/$rel" ] || die "failed to remove $rel"
done < "$REMOVED_LIST"

# Symlink count check (official archive contains hundreds of toybox symlinks).
LINK_COUNT="$(find "$ROOTFS" -type l | wc -l | tr -d ' ')"
log "symlinks in staged rootfs: $LINK_COUNT"
[ "$LINK_COUNT" -ge 200 ] || die "unexpectedly low symlink count: $LINK_COUNT"

# --- Pack -----------------------------------------------------------------
# A couple of build-only metadata files (system/etc/fs_config_*) are mode 000
# in the official archive. Make them owner-readable so a non-root packer can
# read them; this is harmless at runtime (they are not used by the guest).
find "$ROOTFS" -type f ! -readable -exec chmod u+r {} +
TMP_OUT="$OUTPUT.tmp.7z"
rm -f "$TMP_OUT"
log "packing with 7z (LZMA2, -snl preserves symlinks)..."
# 7z stores the paths as rootfs/... relative to $WORK.
(cd "$WORK" && 7z a -t7z -m0=lzma2 -mx=9 -mfb=64 -md=32m -ms=on -mmt=on -snl "$TMP_OUT" rootfs >/dev/null)
mv -f "$TMP_OUT" "$OUTPUT"

# Quick archive sanity check.
7z t "$OUTPUT" >/dev/null || die "archive integrity test failed"
ARCHIVE_LIST="$WORK/archive-list.txt"
7z l -ba "$OUTPUT" > "$ARCHIVE_LIST"
grep -q 'rootfs/init$' "$ARCHIVE_LIST" || die "rootfs/init missing from archive"
grep -q 'rootfs/rom.ini$' "$ARCHIVE_LIST" || die "rootfs/rom.ini missing from archive"

SIZE_ARCHIVE="$(du -m "$OUTPUT" | awk '{print $1}')"
log "done: $OUTPUT (${SIZE_ARCHIVE} MiB)"
log "removed entries: $(wc -l < "$REMOVED_LIST")"
log "rom.ini:"
sed 's/^/    /' "$ROOTFS/rom.ini"

# Save sidecar metadata next to the output for convenience.
cp "$ROOTFS/rom.ini" "${OUTPUT%.7z}.rom.ini"
cp "$REMOVED_LIST" "${OUTPUT%.7z}.removed.txt"
