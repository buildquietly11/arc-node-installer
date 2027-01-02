#!/usr/bin/env bash
# scripts/release-notes-changes.sh — Emit public-facing "What's Changed" bullet
# points for a GitHub Release tag.
#
# Precedence:
#   1. Curated section in CHANGELOG.md matching "## [vX.Y.Z]" or "## [X.Y.Z]".
#   2. Grouped bullet points built from git commit subjects since the previous
#      stable semver tag (New Features, Bug Fixes, Security, Improvements).
#
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

TAG_NAME=""
TARGET_REPO="buildquietly11/arc-node-installer"
CHANGELOG_FILE="CHANGELOG.md"

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/release-notes-changes.sh --tag <vX.Y.Z> [--repo <owner/repo>] [--changelog <path>]

Options:
  --tag <vX.Y.Z>        Release tag to summarize
  --repo <owner/repo>   GitHub repo used for compare links (default: buildquietly11/arc-node-installer)
  --changelog <path>    Path to CHANGELOG.md (default: CHANGELOG.md)
  -h, --help            Show this help message
EOF_USAGE
}

_die() {
  printf '[release-notes][ERROR] %s\n' "$1" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --tag)
      [ "$#" -ge 2 ] || _die "Missing value for --tag"
      TAG_NAME="$2"
      shift 2
      ;;
    --repo)
      [ "$#" -ge 2 ] || _die "Missing value for --repo"
      TARGET_REPO="$2"
      shift 2
      ;;
    --changelog)
      [ "$#" -ge 2 ] || _die "Missing value for --changelog"
      CHANGELOG_FILE="$2"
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

[ -n "$TAG_NAME" ] || _die "Missing --tag"
RE_TAG='^v[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9._-]+)?$'
if ! [[ "$TAG_NAME" =~ $RE_TAG ]]; then
  _die "Invalid release tag format: ${TAG_NAME}"
fi
VER_NO_V="${TAG_NAME#v}"

# Find the previous stable vMAJOR.MINOR.PATCH tag strictly before TAG_NAME.
PREV_TAG=""
if git rev-parse --git-dir >/dev/null 2>&1; then
  PREV_TAG="$(git tag -l 'v*' | awk -v cur="$TAG_NAME" '
    function cmp(a, b,   ap, bp, i) {
      split(substr(a, 2), ap, ".")
      split(substr(b, 2), bp, ".")
      for (i = 1; i <= 3; i++) {
        if ((ap[i] + 0) < (bp[i] + 0)) return -1
        if ((ap[i] + 0) > (bp[i] + 0)) return 1
      }
      return 0
    }
    $0 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ {
      if (cur ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/) {
        if (cmp($0, cur) < 0) {
          split(substr($0, 2), p, ".")
          printf "%d %d %d %s\n", p[1], p[2], p[3], $0
        }
      } else {
        split(substr($0, 2), p, ".")
        printf "%d %d %d %s\n", p[1], p[2], p[3], $0
      }
    }
  ' | sort -n -k1,1 -k2,2 -k3,3 | awk 'END { print $4 }')"
fi

# 1. Prefer curated public-facing release notes from CHANGELOG.md.
FOUND_CURATED="false"
if [ -r "$CHANGELOG_FILE" ]; then
  CURATED="$(awk -v tag="$TAG_NAME" -v ver="$VER_NO_V" '
    BEGIN { in_sec = 0; lines = 0 }
    /^## \[/ {
      if (in_sec) exit
      header = $0
      sub(/^## \[/, "", header)
      sub(/\].*$/, "", header)
      if (header == tag || header == ver) {
        in_sec = 1
        next
      }
    }
    in_sec {
      buf[++lines] = $0
    }
    END {
      start = 1
      while (start <= lines && buf[start] ~ /^[[:space:]]*$/) start++
      end = lines
      while (end >= start && buf[end] ~ /^[[:space:]]*$/) end--
      for (i = start; i <= end; i++) print buf[i]
    }
  ' "$CHANGELOG_FILE")"
  if [ -n "$CURATED" ]; then
    printf '%s\n' "$CURATED"
    FOUND_CURATED="true"
  fi
fi

# 2. Fallback: generate clean grouped bullets from git commits.
if [ "$FOUND_CURATED" = "false" ]; then
  if git rev-parse --git-dir >/dev/null 2>&1; then
    RANGE_END="HEAD"
    if git rev-parse -q --verify "refs/tags/${TAG_NAME}" >/dev/null 2>&1; then
      RANGE_END="$TAG_NAME"
    fi
    if [ -n "$PREV_TAG" ] && git rev-parse -q --verify "refs/tags/${PREV_TAG}" >/dev/null 2>&1; then
      LOG_RANGE="${PREV_TAG}..${RANGE_END}"
    else
      LOG_RANGE="${RANGE_END}"
    fi

    RAW_LOG="$(git log --no-merges --format='%s' "$LOG_RANGE" 2>/dev/null || true)"
    FEATS=""
    FIXES=""
    SECS=""
    OTHER=""

    while IFS= read -r subj; do
      [ -n "$subj" ] || continue
      lower="$(printf '%s' "$subj" | tr '[:upper:]' '[:lower:]')"
      case "$lower" in
        release\ v*|chore\(release\):*|bump\ version*)
          continue
          ;;
      esac

      # Strip conventional prefix like "feat(dmg): " when presenting to users.
      clean="$(printf '%s' "$subj" | awk '
        {
          if (match($0, /^[A-Za-z]+(\([^)]+\))?!?:[[:space:]]*/)) {
            rest = substr($0, RLENGTH + 1)
            if (length(rest) > 0) {
              print toupper(substr(rest, 1, 1)) substr(rest, 2)
              next
            }
          }
          print $0
        }
      ')"

      case "$lower" in
        feat:*|feat\(*|feature:*|feature\(*|add\ *)
          FEATS="${FEATS}- ${clean}
"
          ;;
        fix:*|fix\(*|bugfix:*|bugfix\(*|hotfix:*|hotfix\(*)
          FIXES="${FIXES}- ${clean}
"
          ;;
        sec:*|sec\(*|security:*|security\(*)
          SECS="${SECS}- ${clean}
"
          ;;
        *)
          OTHER="${OTHER}- ${clean}
"
          ;;
      esac
    done <<EOF_LOG
$RAW_LOG
EOF_LOG

    EMITTED="false"
    if [ -n "$FEATS" ]; then
      printf '#### New Features\n%s\n' "$FEATS"
      EMITTED="true"
    fi
    if [ -n "$FIXES" ]; then
      printf '#### Bug Fixes\n%s\n' "$FIXES"
      EMITTED="true"
    fi
    if [ -n "$SECS" ]; then
      printf '#### Security\n%s\n' "$SECS"
      EMITTED="true"
    fi
    if [ -n "$OTHER" ]; then
      printf '#### Improvements & Other\n%s\n' "$OTHER"
      EMITTED="true"
    fi
    if [ "$EMITTED" = "false" ]; then
      printf -- '- Maintenance release with updated checksums and artifacts.\n'
    fi
  else
    printf -- '- Maintenance release with updated checksums and artifacts.\n'
  fi
fi

if [ -n "$PREV_TAG" ]; then
  printf '\n**Full Changelog:** https://github.com/%s/compare/%s...%s\n' "$TARGET_REPO" "$PREV_TAG" "$TAG_NAME"
fi
