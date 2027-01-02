#!/usr/bin/env bats
# tests/release.bats — Next-tag helper for the official installer release workflow.

setup() {
  REPO_ROOT="$(CDPATH='' cd -- "${BATS_TEST_DIRNAME}/.." && pwd -P)"
}

@test "next-release-tag increments the latest stable patch" {
  TAG_REPO="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-tag.XXXXXX")"
  git -C "$TAG_REPO" init -q
  git -C "$TAG_REPO" config user.email "ci@example.com"
  git -C "$TAG_REPO" config user.name "CI"
  printf 'seed\n' > "${TAG_REPO}/README"
  git -C "$TAG_REPO" add README
  git -C "$TAG_REPO" commit -q -m "seed"
  git -C "$TAG_REPO" tag v1.0.4
  git -C "$TAG_REPO" tag v1.0.5
  git -C "$TAG_REPO" tag v1.0.0-rc.1
  cp "${REPO_ROOT}/scripts/next-release-tag.sh" "${TAG_REPO}/next-release-tag.sh"
  run bash -c "cd \"$TAG_REPO\" && bash ./next-release-tag.sh"
  rm -rf "$TAG_REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "v1.0.6" ]
}

@test "next-release-tag increments an explicit predecessor" {
  run bash "${REPO_ROOT}/scripts/next-release-tag.sh" --from v1.0.5
  [ "$status" -eq 0 ]
  [ "$output" = "v1.0.6" ]
}

@test "next-release-tag rejects a non-stable tag" {
  run bash "${REPO_ROOT}/scripts/next-release-tag.sh" --from v1.0.0-rc.1
  [ "$status" -ne 0 ]
}

@test "release-notes-changes prefers curated CHANGELOG.md section" {
  RN_REPO="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-rn.XXXXXX")"
  git -C "$RN_REPO" init -q
  git -C "$RN_REPO" config user.email "ci@example.com"
  git -C "$RN_REPO" config user.name "CI"
  printf 'seed\n' > "${RN_REPO}/README"
  git -C "$RN_REPO" add README
  git -C "$RN_REPO" commit -q -m "seed"
  git -C "$RN_REPO" tag v1.0.9
  printf 'next\n' > "${RN_REPO}/README"
  git -C "$RN_REPO" add README
  git -C "$RN_REPO" commit -q -m "feat: internal commit message"
  git -C "$RN_REPO" tag v1.0.10
  cat > "${RN_REPO}/CHANGELOG.md" <<'EOF_CL'
## [Unreleased]
- Unreleased item

## [v1.0.10] - 2027-01-02
#### Bug Fixes
- Fixed auto-detection for ngrok tunnels.

## [v1.0.9] - 2027-01-02
- Older release item
EOF_CL
  run bash -c "cd \"$RN_REPO\" && bash \"${REPO_ROOT}/scripts/release-notes-changes.sh\" --tag v1.0.10"
  rm -rf "$RN_REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"#### Bug Fixes"* ]]
  [[ "$output" == *"Fixed auto-detection for ngrok tunnels."* ]]
  [[ "$output" == *"https://github.com/buildquietly11/arc-node-installer/compare/v1.0.9...v1.0.10"* ]]
  [[ "$output" != *"Unreleased item"* ]]
  [[ "$output" != *"Older release item"* ]]
}

@test "release-notes-changes groups git commits when CHANGELOG entry is absent" {
  RN_REPO="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-rn.XXXXXX")"
  git -C "$RN_REPO" init -q
  git -C "$RN_REPO" config user.email "ci@example.com"
  git -C "$RN_REPO" config user.name "CI"
  printf 'v1\n' > "${RN_REPO}/README"
  git -C "$RN_REPO" add README
  git -C "$RN_REPO" commit -q -m "seed"
  git -C "$RN_REPO" tag v1.0.9
  printf 'v2\n' > "${RN_REPO}/README"
  git -C "$RN_REPO" add README
  git -C "$RN_REPO" commit -q -m "feat(cli): add presets command"
  printf 'v3\n' > "${RN_REPO}/README"
  git -C "$RN_REPO" add README
  git -C "$RN_REPO" commit -q -m "fix(tunnel): handle EOF race"
  printf 'v4\n' > "${RN_REPO}/README"
  git -C "$RN_REPO" add README
  git -C "$RN_REPO" commit -q -m "sec: enforce strict checksum check"
  git -C "$RN_REPO" tag v1.0.10
  run bash -c "cd \"$RN_REPO\" && bash \"${REPO_ROOT}/scripts/release-notes-changes.sh\" --tag v1.0.10 --changelog missing.md"
  rm -rf "$RN_REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"#### New Features"* ]]
  [[ "$output" == *"- Add presets command"* ]]
  [[ "$output" == *"#### Bug Fixes"* ]]
  [[ "$output" == *"- Handle EOF race"* ]]
  [[ "$output" == *"#### Security"* ]]
  [[ "$output" == *"- Enforce strict checksum check"* ]]
  [[ "$output" == *"compare/v1.0.9...v1.0.10"* ]]
}

