#!/usr/bin/env bash
# scripts/make-app-icon.sh — Build AppIcon.icns from the orange brand PNG.
# Requires macOS sips and iconutil. Compatible with stock macOS /bin/bash 3.2.57+.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/make-app-icon.sh --png <transparent.png> --out <AppIcon.icns>

Options:
  --png <path>    Transparent 512x512 source PNG
  --out <path>    Output .icns path
  -h, --help      Show this help message
EOF_USAGE
}

_die() {
  printf '[make-app-icon][ERROR] %s\n' "$1" >&2
  exit 1
}

PNG=""
OUT=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --png)
      [ "$#" -ge 2 ] || _die "Missing value for --png"
      PNG="$2"
      shift 2
      ;;
    --out)
      [ "$#" -ge 2 ] || _die "Missing value for --out"
      OUT="$2"
      shift 2
      ;;
    -h|--help)
      _usage
      exit 0
      ;;
    *)
      _die "Unknown option: $1"
      ;;
  esac
done

[ -n "$PNG" ] || _die "Missing --png"
[ -n "$OUT" ] || _die "Missing --out"
[ -f "$PNG" ] || _die "Icon PNG not found: ${PNG}"

if [ "$(uname -s 2>/dev/null || printf '')" != "Darwin" ]; then
  _die "icns creation requires macOS sips and iconutil."
fi
command -v sips >/dev/null 2>&1 || _die "sips is required."
command -v iconutil >/dev/null 2>&1 || _die "iconutil is required."

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-icon.XXXXXX")" || _die "mktemp failed"
trap 'rm -rf "$WORKDIR"' EXIT INT TERM
ICONSET="${WORKDIR}/AppIcon.iconset"
mkdir -p "$ICONSET" || _die "Failed to create iconset."

_resize() {
  size="$1"
  name="$2"
  sips -z "$size" "$size" "$PNG" --out "${ICONSET}/${name}" >/dev/null \
    || _die "sips failed for ${name}"
}

_resize 16 icon_16x16.png
_resize 32 icon_16x16@2x.png
_resize 32 icon_32x32.png
_resize 64 icon_32x32@2x.png
_resize 128 icon_128x128.png
_resize 256 icon_128x128@2x.png
_resize 256 icon_256x256.png
_resize 512 icon_256x256@2x.png
_resize 512 icon_512x512.png
_resize 1024 icon_512x512@2x.png

mkdir -p "$(dirname "$OUT")" || _die "Failed to create output directory."
iconutil -c icns "$ICONSET" -o "$OUT" || _die "iconutil failed."
[ -f "$OUT" ] || _die "icns was not created: ${OUT}"
printf '[make-app-icon][OK] Wrote %s\n' "$OUT"
