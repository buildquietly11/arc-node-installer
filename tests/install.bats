#!/usr/bin/env bats
# tests/install.bats — Milestone M1 unit & integration tests for arc-node-installer.

setup() {
  REPO_ROOT="$(CDPATH='' cd -- "${BATS_TEST_DIRNAME}/.." && pwd -P)"
  TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-bats.XXXXXX")"

  # shellcheck source=lib/address.sh
  . "${REPO_ROOT}/lib/address.sh"
  # shellcheck source=lib/hardware.sh
  . "${REPO_ROOT}/lib/hardware.sh"
  # shellcheck source=lib/checksums.sh
  . "${REPO_ROOT}/lib/checksums.sh"
  # shellcheck source=lib/config_gen.sh
  . "${REPO_ROOT}/lib/config_gen.sh"
  # shellcheck source=lib/service.sh
  . "${REPO_ROOT}/lib/service.sh"

  VALID_P2WPKH="bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
  VALID_P2WSH="bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3"
  VALID_P2TR="bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr"
  VALID_P2PKH="1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa"
  VALID_P2SH="3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy"
  VALID_PUBKEY="$(awk 'BEGIN{for(i=0;i<128;i++) printf "b"}')"
}

teardown() {
  rm -rf "$TEST_TMP"
}

file_mode() {
  stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"
}

# --- lib/address.sh ---

@test "address: accepts valid BIP-173 P2WPKH (lower and upper)" {
  run arc_validate_address "$VALID_P2WPKH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2wpkh" ]

  local upper
  upper="$(printf '%s' "$VALID_P2WPKH" | tr '[:lower:]' '[:upper:]')"
  run arc_validate_address "$upper"
  [ "$status" -eq 0 ]
  [ "$output" = "p2wpkh" ]
}

@test "address: accepts valid BIP-173 P2WSH (32-byte witness v0)" {
  run arc_validate_address "$VALID_P2WSH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2wsh" ]
}

@test "address: accepts valid BIP-350 P2TR (Taproot v1)" {
  run arc_validate_address "$VALID_P2TR"
  [ "$status" -eq 0 ]
  [ "$output" = "p2tr" ]

  run arc_validate_address "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0"
  [ "$status" -eq 0 ]
  [ "$output" = "p2tr" ]
}

@test "address: accepts valid Base58Check P2PKH (1...) and P2SH (3...)" {
  run arc_validate_address "$VALID_P2PKH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2pkh" ]

  run arc_validate_address "$VALID_P2SH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2sh" ]
}

@test "address: rejects invalid checksums, mixed case, Bech32-on-v1, witness v2, P2A, testnet" {
  run arc_validate_address "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t5"
  [ "$status" -ne 0 ]

  run arc_validate_address "Bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
  [ "$status" -ne 0 ]

  # Bech32 (constant 1) instead of Bech32m on witness v1
  run arc_validate_address "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqh2y7hd"
  [ "$status" -ne 0 ]

  # Witness v2 (BIP-350 vector)
  run arc_validate_address "bc1zw508d6qejxtdg4y5r3zarvaryvaxxpcs"
  [ "$status" -ne 0 ]

  # Pay-to-Anchor (2-byte v1 program)
  run arc_validate_address "bc1pfeessrawgf"
  [ "$status" -ne 0 ]

  # Bad Base58Check checksum
  run arc_validate_address "1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNb"
  [ "$status" -ne 0 ]

  # Testnet / regtest prefixes
  run arc_validate_address "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx"
  [ "$status" -ne 0 ]
  run arc_validate_address "mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn"
  [ "$status" -ne 0 ]
  run arc_validate_address "2MzQwSSnBHWHqSAqtTVQ6v47XtaisrJa1Vc"
  [ "$status" -ne 0 ]
}

@test "address: rejects xbt1... by default and allows with --allow-legacy-xbt-prefix" {
  local legacy="xbt1qw508d6qejxtdg4y5r3zarvary0c5xw7k9a1b2c"
  run arc_validate_address "$legacy"
  [ "$status" -ne 0 ]

  run arc_validate_address "$legacy" --allow-legacy-xbt-prefix
  [ "$status" -eq 0 ]
  [ "$output" = "legacy-xbt-mock" ]
}

@test "address: rejects WIF, xprv/zprv/tprv, 64-hex, and seed phrases WITHOUT echoing secret" {
  local wif_u wif_c xprv zprv tprv
  wif_u="5$(awk 'BEGIN{for(i=0;i<50;i++) printf "H"}')"
  wif_c="K$(awk 'BEGIN{for(i=0;i<51;i++) printf "y"}')"
  xprv="xprv$(awk 'BEGIN{for(i=0;i<60;i++) printf "a"}')"
  zprv="zprv$(awk 'BEGIN{for(i=0;i<60;i++) printf "b"}')"
  tprv="tprv$(awk 'BEGIN{for(i=0;i<60;i++) printf "c"}')"
  local hex64="deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  local seed12="alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo lima"
  local seed24="${seed12} mike november oscar papa quebec romeo sierra tango uniform victor whiskey xray"

  for secret in "$wif_u" "$wif_c" "$xprv" "$zprv" "$tprv" "$hex64" "$seed12" "$seed24"; do
    run arc_validate_address "$secret"
    [ "$status" -ne 0 ]
    [[ "$output" != *"$secret"* ]]
  done
}

@test "address: arc_sanitize_worker cleans punctuation, spaces, leading dot, and length" {
  run arc_sanitize_worker "  ..My M4 Mac!@# Rig..  "
  [ "$status" -eq 0 ]
  [ "$output" = "My-M4-Mac-Rig" ]

  local long_name
  long_name="$(printf 'w%.0s' $(awk 'BEGIN{for(i=1;i<=70;i++) print i}'))"
  run arc_sanitize_worker "$long_name"
  [ "$status" -eq 0 ]
  [ "${#output}" -eq 48 ]
}

# --- lib/hardware.sh ---

@test "hardware: selects expected profiles for M4 macOS, Intel macOS, Linux desktop, Linux laptop, and VPS" {
  ARC_TEST_UNAME_S="Darwin" ARC_TEST_UNAME_M="arm64" ARC_TEST_CPU_BRAND="Apple M4" ARC_TEST_RAM_MB="16384" ARC_TEST_DISK_FREE_GB="100" ARC_TEST_HAS_BATTERY="true" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_OS" = "macos" ]
  [ "$ARC_ARCH" = "arm64" ]
  [ "$ARC_PROFILE_NAME" = "macOS Apple Silicon / Laptop" ]
  [ "$ARC_PRUNE_MB" -eq 5500 ]
  [ "$ARC_TXINDEX" -eq 0 ]
  [ "$ARC_BLOCKMAXWEIGHT" -eq 785000 ]
  [ "$ARC_BLOCKRESERVEDWEIGHT" -eq 66000 ]

  ARC_TEST_UNAME_S="Darwin" ARC_TEST_UNAME_M="x86_64" ARC_TEST_RAM_MB="16384" ARC_TEST_DISK_FREE_GB="100" ARC_TEST_HAS_BATTERY="true" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_PROFILE_NAME" = "macOS Intel / Laptop" ]
  [ "$ARC_PRUNE_MB" -eq 5500 ]

  ARC_TEST_UNAME_S="Linux" ARC_TEST_UNAME_M="x86_64" ARC_TEST_RAM_MB="32768" ARC_TEST_DISK_FREE_GB="100" ARC_TEST_HAS_BATTERY="false" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_PROFILE_NAME" = "Linux Desktop / Home Server" ]
  [ "$ARC_PRUNE_MB" -eq 10000 ]
  [ "$ARC_DBCACHE_MB" -eq 1024 ]
  [ "$ARC_TXINDEX" -eq 0 ]

  ARC_TEST_UNAME_S="Linux" ARC_TEST_UNAME_M="x86_64" ARC_TEST_RAM_MB="8192" ARC_TEST_DISK_FREE_GB="50" ARC_TEST_HAS_BATTERY="true" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_PROFILE_NAME" = "Linux Laptop / Compact" ]
  [ "$ARC_PRUNE_MB" -eq 5500 ]

  arc_select_profile "vps" ""
  [ "$ARC_PRUNE_MB" -eq 0 ]
  [ "$ARC_TXINDEX" -eq 1 ]

  # Pruned VPS must never enable txindex
  arc_select_profile "vps" "10000"
  [ "$ARC_PRUNE_MB" -eq 10000 ]
  [ "$ARC_TXINDEX" -eq 0 ]
}

@test "hardware: rejects prune-mb below 550 and checks disk preflight" {
  ARC_TEST_UNAME_S="Linux" ARC_TEST_UNAME_M="x86_64" ARC_TEST_DISK_FREE_GB="5" arc_detect_platform
  run arc_select_profile "local" "200"
  [ "$status" -ne 0 ]

  ARC_PRUNE_MB=5500
  run arc_check_preflight "true"
  [ "$status" -eq 0 ]
  [[ "$output" == *"warning"* ]]

  run arc_check_preflight "false"
  [ "$status" -ne 0 ]
}

@test "hardware: arc_detect_lan_ip returns a valid IPv4 address" {
  run arc_detect_lan_ip
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
}

# --- lib/checksums.sh ---

@test "checksums: returns exact pinned SHA-256 values for all 4 MVP OS/arch pairs" {
  run arc_knots_asset macos arm64
  [ "$status" -eq 0 ]
  [[ "$output" == *"bitcoin-29.4.3.knots20260508-arm64-apple-darwin.tar.gz 5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115"* ]]

  run arc_knots_asset macos x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"43fc171bba9b54944b69790ea77bb81b4214ec1f8b54862dd927a380fbcb9d57"* ]]

  run arc_knots_asset linux x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"4c67f1139b668fc3b98e339dd16112c636b2c0f42c2294b98fb92d1d27943e24"* ]]

  run arc_knots_asset linux aarch64
  [ "$status" -eq 0 ]
  [[ "$output" == *"ec968672b3733751c09f3805987bd1962a4a033737d4d9334328f77298b5d7b0"* ]]

  run arc_ratum_asset macos arm64
  [ "$status" -eq 0 ]
  [[ "$output" == *"ratum-gateway-0.1.74-aarch64-macos.tar.gz 147da6b714159f65bc201c635f6429e7cae51fc3c08b5f184378baa0763ac8e7"* ]]

  run arc_ratum_asset macos x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"078696066543998682533bad698e5a17466cbe5c4f8c4fdb14281f90a634d7dd"* ]]

  run arc_ratum_asset linux x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"e55e92502fba17923023dd9550c8fa601d1680b4fc233035465765587eb71c15"* ]]

  run arc_ratum_asset linux arm64
  [ "$status" -eq 0 ]
  [[ "$output" == *"281b3b111ac6958530cad507fb3b6ef6d61621bf68225778a1d6c4d776d45d98"* ]]
}

@test "checksums: arc_download_and_verify verifies, extracts nested binary, and blocks tampered/http" {
  local pkg_root="${TEST_TMP}/pkg/nested/bin"
  local archive="${TEST_TMP}/ratum-test.tar.gz"
  local dest="${TEST_TMP}/installed"
  mkdir -p "$pkg_root"
  printf '#!/usr/bin/env bash\necho "ratum-gateway 0.1.74"\n' > "${pkg_root}/ratum-gateway"
  chmod 0755 "${pkg_root}/ratum-gateway"
  tar -czf "$archive" -C "${TEST_TMP}/pkg" .

  local real_sha bad_sha
  real_sha="$(arc_sha256_file "$archive")"
  bad_sha="$(awk 'BEGIN{for(i=0;i<64;i++) printf "0"}')"

  # Reject plain http://
  run arc_download_and_verify "http://example.com/ratum-test.tar.gz" "ratum-test.tar.gz" "$real_sha" "$dest" ratum-gateway
  [ "$status" -ne 0 ]

  # Reject mismatched SHA-256 without installing
  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "ratum-test.tar.gz" "$bad_sha" "$dest" ratum-gateway
  [ "$status" -ne 0 ]
  [ ! -e "${dest}/ratum-gateway" ]

  # Succeed with valid SHA-256
  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "ratum-test.tar.gz" "$real_sha" "$dest" ratum-gateway
  [ "$status" -eq 0 ]
  [ -x "${dest}/ratum-gateway" ]
}

# --- lib/config_gen.sh ---

@test "config_gen: maps all hash tiers and local-miner starter override" {
  arc_vardiff_for_tier starter local-miner
  [ "$ARC_VARDIFF_MIN" -eq 512 ]
  arc_vardiff_for_tier starter spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 4096 ]
  arc_vardiff_for_tier small spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 65536 ]
  arc_vardiff_for_tier medium spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 262144 ]
  arc_vardiff_for_tier large spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 8388608 ]
}

@test "config_gen: writes 0600 bitcoin.conf and datum_gateway_config.json with charity split" {
  export ARC_CONFIG_DIR="${TEST_TMP}/cfg"
  export ARC_ADDRESS="$VALID_P2WPKH"
  export ARC_POOL_MODE="pool"
  export ARC_POOL_PUBKEY="$VALID_PUBKEY"
  export ARC_ENABLE_CHARITY_SPLIT="true"
  export ARC_CHARITY_ADDRESS="$VALID_P2TR"
  export ARC_PRUNE_MB="5500"
  export ARC_TXINDEX="1"
  export ARC_VARDIFF_MIN="65536"

  arc_write_bitcoin_conf "${ARC_CONFIG_DIR}/knots/bitcoin.conf"
  arc_write_gateway_config "${ARC_CONFIG_DIR}/config/datum_gateway_config.json"

  [ "$(file_mode "${ARC_CONFIG_DIR}/knots/bitcoin.conf")" = "600" ]
  [ "$(file_mode "${ARC_CONFIG_DIR}/config/datum_gateway_config.json")" = "600" ]
  ! grep -q "txindex=1" "${ARC_CONFIG_DIR}/knots/bitcoin.conf"

  jq -e --arg ch "$VALID_P2TR" '
    .stratum.require_address_username == true and
    .stratum.username_modifiers.charity[$ch] == 0.005 and
    .stratum.username_modifiers.charity[""] == 0.995 and
    .api.listen_addr == "127.0.0.1" and
    .api.miner_listen_addr == "127.0.0.1"
  ' "${ARC_CONFIG_DIR}/config/datum_gateway_config.json" >/dev/null
}

# --- install.sh ---

@test "install.sh: --help exits cleanly" {
  run bash "${REPO_ROOT}/install.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Arc Node Installer"* ]]
}

@test "install.sh: --dry-run creates zero files and prints M4/order-card plan" {
  local dry_dir="${TEST_TMP}/never-created"
  run bash "${REPO_ROOT}/install.sh" --dry-run --config-dir "$dry_dir" --address "$VALID_P2WPKH" --worker m4-macbook
  [ "$status" -eq 0 ]
  [ ! -e "$dry_dir" ]
  [[ "$output" == *"blockmaxweight=785000"* ]]
  [[ "$output" == *"blockreservedweight=66000"* ]]
  [[ "$output" == *"MININGRIGRENTALS"* ]]
  [[ "$output" == *"25,920 blocks"* ]]
  [[ "$output" == *"https://pool-server.vercel.app/?miner=${VALID_P2WPKH}"* ]]
}

@test "install.sh: rejects secret passed to --address without echoing it" {
  local secret="deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  run bash "${REPO_ROOT}/install.sh" --dry-run --address "$secret"
  [ "$status" -ne 0 ]
  [[ "$output" != *"$secret"* ]]
}

@test "install.sh: blocks live pooled launch when pool_pubkey is still staging placeholder" {
  local cfg_dir="${TEST_TMP}/blocked"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --config-dir "$cfg_dir" --address "$VALID_P2WPKH" --worker test-rig
  [ "$status" -ne 0 ]
  [[ "$output" == *"placeholder"* ]]
}

@test "install.sh: --no-launch --pool-mode solo writes 0700/0600 configs cleanly" {
  local solo_dir="${TEST_TMP}/solo"
  ARC_SKIP_DOWNLOAD=1 run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch \
    --pool-mode solo --config-dir "$solo_dir" --address "$VALID_P2WPKH" --worker solo-rig
  [ "$status" -eq 0 ]
  [ "$(file_mode "$solo_dir")" = "700" ]
  [ "$(file_mode "${solo_dir}/knots/bitcoin.conf")" = "600" ]
  [ "$(file_mode "${solo_dir}/config/datum_gateway_config.json")" = "600" ]
  [ "$(file_mode "${solo_dir}/config/state.env")" = "600" ]
  jq -e '.datum.pooled_mining_only == false and .datum.pool_host == ""' "${solo_dir}/config/datum_gateway_config.json" >/dev/null
}

@test "install.sh: --no-launch --pool-mode pool works with explicit 128-hex pubkey and charity split" {
  local pool_dir="${TEST_TMP}/pool"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
    --enable-charity-split --charity-address "$VALID_P2TR" \
    --config-dir "$pool_dir" --address "$VALID_P2WPKH" --worker pool-rig
  [ "$status" -eq 0 ]
  [[ "$output" == *"${VALID_P2WPKH}.pool-rig~charity"* ]]
  jq -e --arg pk "$VALID_PUBKEY" --arg ch "$VALID_P2TR" '
    .datum.pool_pubkey == $pk and
    .datum.pooled_mining_only == true and
    .stratum.username_modifiers.charity[$ch] == 0.005 and
    .stratum.username_modifiers.charity[""] == 0.995
  ' "${pool_dir}/config/datum_gateway_config.json" >/dev/null
}

# --- Security hardening regressions ---

@test "config_gen.sh: _arc_json_escape handles backslash, quote, newline, and 0x01 under compat32" {
  run bash -c '
    set -euo pipefail
    shopt -s compat32
    source "$1"
    raw=$'\''a\\b"c\nd\x01e\tf\rg'\''
    esc="$(_arc_json_escape "$raw")"
    json="$(printf "{\"k\":\"%s\"}" "$esc")"
    printf "%s" "$json" | jq -e --arg exp "$raw" ".k == \$exp" >/dev/null
  ' _ "${REPO_ROOT}/lib/config_gen.sh"
  [ "$status" -eq 0 ]
}

@test "install.sh: rejects invalid --pool-host, javascript: --dashboard-url, and newline --config-dir" {
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --pool-host 'bad host"inject'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid --pool-host"* ]]

  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --dashboard-url 'javascript:alert(1)'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid --dashboard-url"* ]]

  local nl_dir=$'/tmp/arc-bad\ninjected'
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --config-dir "$nl_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid --config-dir"* ]]
}

@test "address.sh: arc_check_not_secret rejects leading-newline WIF without echoing it" {
  source "${REPO_ROOT}/lib/address.sh"
  local wif="5HueCGU8rMjxEXxiPuD5BDku4MkFqeZyd4dZ1jvhTVqvbTLvyTJ"
  local payload=$'\n'"${wif}"
  run arc_check_not_secret "$payload"
  [ "$status" -ne 0 ]
  [[ "$output" == *"WIF private key"* ]]
  [[ "$output" != *"$wif"* ]]
}

@test "checksums.sh: arc_download_and_verify rejects Tar-Slip (../evil) archive before extraction" {
  source "${REPO_ROOT}/lib/checksums.sh"
  local src_root="${TEST_TMP}/tarslip-src"
  local archive="${TEST_TMP}/tarslip.tar.gz"
  local dest_dir="${TEST_TMP}/tarslip-dest"
  local escaped_target="${TEST_TMP}/evil"
  mkdir -p "${src_root}/sub"
  printf '#!/bin/sh\necho evil\n' > "${src_root}/evil"
  chmod 0755 "${src_root}/evil"
  # Create an archive preserving a ../evil member path (-P prevents tar from stripping ../).
  tar -czPf "$archive" -C "${src_root}/sub" ../evil

  local sha
  sha="$(arc_sha256_file "$archive")"
  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "tarslip.tar.gz" "$sha" "$dest_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"path traversal"* ]]
  [ ! -e "$escaped_target" ]
  [ ! -e "${dest_dir}/evil" ]
}

@test "install.sh: VPS hash-source defaults config_dir to /etc/arcxbt" {
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --hash-source vps --address "$VALID_P2WPKH" --worker vps-rig
  [ "$status" -eq 0 ]
  [[ "$output" == *"Install Dir : /etc/arcxbt"* ]]
  [[ "$output" == *"/etc/arcxbt/datum_gateway_config.json"* ]]
  [[ "$output" == *"/etc/arcxbt/state.env"* ]]
  [[ "$output" == *"/var/lib/arcxbt/knots/bitcoin.conf"* ]]
}

# --- Milestone M2: lib/service.sh ---

@test "service.sh: macOS local mode generates M4 Background/LowPriorityIO plists with XML escaping" {
  local la_dir="${TEST_TMP}/LaunchAgents"
  local cfg_dir="${TEST_TMP}/a&b<c>\"'dir"

  ARC_TEST_UNAME_S="Darwin" \
  ARC_LAUNCHAGENTS_DIR="$la_dir" \
  ARC_SERVICE_NO_ACTIVATE=1 \
    run arc_install_services "local" "$cfg_dir" "true"
  [ "$status" -eq 0 ]

  [ -f "${la_dir}/com.arcxbt.knots.plist" ]
  [ -f "${la_dir}/com.arcxbt.ratum-gateway.plist" ]
  [ -f "${la_dir}/com.arcxbt.tunnel.plist" ]
  [ "$(file_mode "${la_dir}/com.arcxbt.knots.plist")" = "600" ]
  [ "$(file_mode "${la_dir}/com.arcxbt.ratum-gateway.plist")" = "600" ]

  # M4 Efficiency-core scheduling on knots plist only
  grep -Fq "<key>ProcessType</key>" "${la_dir}/com.arcxbt.knots.plist"
  grep -Fq "<string>Background</string>" "${la_dir}/com.arcxbt.knots.plist"
  grep -Fq "<key>LowPriorityIO</key>" "${la_dir}/com.arcxbt.knots.plist"
  ! grep -Fq "<key>ProcessType</key>" "${la_dir}/com.arcxbt.ratum-gateway.plist"

  # XML escaping of &, <, >, ", '
  grep -Fq "a&amp;b&lt;c&gt;&quot;&apos;dir" "${la_dir}/com.arcxbt.knots.plist"
  grep -Fq "a&amp;b&lt;c&gt;&quot;&apos;dir" "${la_dir}/com.arcxbt.ratum-gateway.plist"
}

@test "service.sh: Linux local mode generates systemd --user units with Restart=always and NoNewPrivileges=true" {
  local unit_dir="${TEST_TMP}/systemd-user"
  local cfg_dir="${TEST_TMP}/node%100"

  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
  ARC_SERVICE_NO_ACTIVATE=1 \
    run arc_install_services "local" "$cfg_dir" "true"
  [ "$status" -eq 0 ]

  [ -f "${unit_dir}/arc-knots.service" ]
  [ -f "${unit_dir}/arc-ratum-gateway.service" ]
  [ -f "${unit_dir}/arc-tunnel.service" ]
  [ "$(file_mode "${unit_dir}/arc-knots.service")" = "600" ]

  grep -Fq "Restart=always" "${unit_dir}/arc-knots.service"
  grep -Fq "NoNewPrivileges=true" "${unit_dir}/arc-knots.service"
  grep -Fq "WantedBy=default.target" "${unit_dir}/arc-knots.service"
  grep -Fq "node%%100" "${unit_dir}/arc-knots.service"
  grep -Fq "Restart=always" "${unit_dir}/arc-ratum-gateway.service"
  grep -Fq "NoNewPrivileges=true" "${unit_dir}/arc-ratum-gateway.service"
}

@test "service.sh: VPS mode generates system systemd units under arcnode" {
  local sys_dir="${TEST_TMP}/systemd-system"
  local cfg_dir="${TEST_TMP}/vps-cfg"

  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_SYSTEM_DIR="$sys_dir" \
  ARC_SERVICE_NO_ACTIVATE=1 \
    run arc_install_services "vps" "$cfg_dir" "false"
  [ "$status" -eq 0 ]

  [ -f "${sys_dir}/arc-knots.service" ]
  [ -f "${sys_dir}/arc-ratum-gateway.service" ]
  [ ! -e "${sys_dir}/arc-tunnel.service" ]
  grep -Fq "User=arcnode" "${sys_dir}/arc-knots.service"
  grep -Fq "Group=arcnode" "${sys_dir}/arc-knots.service"
  grep -Fq "LimitNOFILE=65535" "${sys_dir}/arc-knots.service"
  grep -Fq "PrivateTmp=true" "${sys_dir}/arc-knots.service"
  grep -Fq "NoNewPrivileges=true" "${sys_dir}/arc-knots.service"
  grep -Fq "WantedBy=multi-user.target" "${sys_dir}/arc-knots.service"
}

@test "service.sh: arc_configure_shell_path is idempotent on macOS and Linux" {
  local mac_home="${TEST_TMP}/mac-home"
  local lin_home="${TEST_TMP}/lin-home"
  mkdir -p "$mac_home" "$lin_home"

  ARC_TEST_UNAME_S="Darwin" ARC_SHELL_HOME="$mac_home" arc_configure_shell_path "${mac_home}/.arcxbt/bin"
  ARC_TEST_UNAME_S="Darwin" ARC_SHELL_HOME="$mac_home" arc_configure_shell_path "${mac_home}/.arcxbt/bin"
  [ "$(grep -Fc "# Added by arc-node-installer" "${mac_home}/.zshrc")" -eq 1 ]
  [ "$(grep -Fc "# Added by arc-node-installer" "${mac_home}/.zprofile")" -eq 1 ]
  grep -Fq '.arcxbt/bin' "${mac_home}/.zshrc"

  ARC_TEST_UNAME_S="Linux" ARC_SHELL_HOME="$lin_home" arc_configure_shell_path "${lin_home}/.arcxbt/bin"
  ARC_TEST_UNAME_S="Linux" ARC_SHELL_HOME="$lin_home" arc_configure_shell_path "${lin_home}/.arcxbt/bin"
  [ "$(grep -Fc "# Added by arc-node-installer" "${lin_home}/.bashrc")" -eq 1 ]
  grep -Fq '.arcxbt/bin' "${lin_home}/.bashrc"
}

@test "service.sh: XML and systemd escapers work identically under shopt -s compat32" {
  run bash -c '
    set -euo pipefail
    shopt -s compat32
    source "$1"
    xml_out="$(_arc_xml_escape "a&b<c>\"'\''d")"
    [ "$xml_out" = "a&amp;b&lt;c&gt;&quot;&apos;d" ]
    sd_out="$(_arc_systemd_escape_arg "/opt/a\\b\"c%d")"
    [ "$sd_out" = "\"/opt/a\\\\b\\\"c%%d\"" ]
  ' _ "${REPO_ROOT}/lib/service.sh"
  [ "$status" -eq 0 ]
}

# --- Milestone M2: bin/arc-node & install.sh wiring ---

@test "install.sh: installs bin/arc-node and service units when not --no-launch" {
  local inst_dir="${TEST_TMP}/inst-m2"
  local unit_dir="${TEST_TMP}/inst-units"

  ARC_SKIP_DOWNLOAD=1 \
  ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_SKIP_LOCAL_SYMLINK=1 \
  ARC_SKIP_SHELL_PATH=1 \
  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run bash "${REPO_ROOT}/install.sh" --non-interactive \
      --pool-mode solo --config-dir "$inst_dir" \
      --address "$VALID_P2WPKH" --worker m2-rig
  [ "$status" -eq 0 ]
  [ -x "${inst_dir}/bin/arc-node" ]
  [ -f "${inst_dir}/lib/service.sh" ]
  [ -f "${unit_dir}/arc-knots.service" ]
  [ -f "${unit_dir}/arc-ratum-gateway.service" ]
}

@test "arc-node: status, rental-card, verify --mode mock, and logs work on installed dir" {
  local node_dir="${TEST_TMP}/node-cli"
  local unit_dir="${TEST_TMP}/node-units"

  ARC_SKIP_DOWNLOAD=1 \
  ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_SKIP_LOCAL_SYMLINK=1 \
  ARC_SKIP_SHELL_PATH=1 \
  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
    bash "${REPO_ROOT}/install.sh" --non-interactive \
      --pool-mode solo --config-dir "$node_dir" \
      --address "$VALID_P2WPKH" --worker cli-rig >/dev/null

  printf 'gateway-line-1\ngateway-line-2\n' > "${node_dir}/logs/ratum-gateway.log"

  ARC_SERVICE_NO_ACTIVATE=1 ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${node_dir}/bin/arc-node" --config-dir "$node_dir" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"$VALID_P2WPKH"* ]]

  run "${node_dir}/bin/arc-node" --config-dir "$node_dir" rental-card
  [ "$status" -eq 0 ]
  [[ "$output" == *"MININGRIGRENTALS"* ]]
  [[ "$output" == *"25,920 blocks"* ]]

  run "${node_dir}/bin/arc-node" --config-dir "$node_dir" verify --mode mock --verbose
  [ "$status" -eq 0 ]
  [[ "$output" == *"All verification stages passed"* ]]

  run "${node_dir}/bin/arc-node" --config-dir "$node_dir" logs gateway --no-follow -n 1
  [ "$status" -eq 0 ]
  [ "$output" = "gateway-line-2" ]
}

@test "arc-node: switch-pool atomically switches solo/arc/custom, preserves admin_password, blocks placeholder" {
  local sp_dir="${TEST_TMP}/switch-pool"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$sp_dir" --address "$VALID_P2WPKH" --worker sp-rig >/dev/null

  local orig_pw
  orig_pw="$(jq -r '.api.admin_password' "${sp_dir}/config/datum_gateway_config.json")"

  # Switch to solo
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool solo --no-restart
  [ "$status" -eq 0 ]
  [ "$(file_mode "${sp_dir}/config/datum_gateway_config.json")" = "600" ]
  jq -e --arg pw "$orig_pw" '
    .datum.pooled_mining_only == false and
    .datum.pool_host == "" and
    .datum.pool_pubkey == "" and
    .api.admin_password == $pw
  ' "${sp_dir}/config/datum_gateway_config.json" >/dev/null

  # Refuses switching to arc when pools.json still has placeholder pubkey and no --pool-pubkey given
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool arc --no-restart
  [ "$status" -ne 0 ]
  [[ "$output" == *"placeholder"* ]]

  # Switch to custom with explicit 128-hex pubkey
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool custom \
    --pool-host "datum.custom.example" --pool-port 23335 --pool-pubkey "$VALID_PUBKEY" --no-restart
  [ "$status" -eq 0 ]
  jq -e --arg pk "$VALID_PUBKEY" --arg pw "$orig_pw" '
    .datum.pooled_mining_only == true and
    .datum.pool_host == "datum.custom.example" and
    .datum.pool_port == 23335 and
    .datum.pool_pubkey == $pk and
    .api.admin_password == $pw
  ' "${sp_dir}/config/datum_gateway_config.json" >/dev/null
}

@test "arc-node: uninstall preserves knots/ chainstate unless --purge-data --yes is passed" {
  local un_dir="${TEST_TMP}/uninstall-test"
  local unit_dir="${TEST_TMP}/uninstall-units"

  ARC_SKIP_DOWNLOAD=1 \
  ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_SKIP_LOCAL_SYMLINK=1 \
  ARC_SKIP_SHELL_PATH=1 \
  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
    bash "${REPO_ROOT}/install.sh" --non-interactive \
      --pool-mode solo --config-dir "$un_dir" \
      --address "$VALID_P2WPKH" --worker un-rig >/dev/null

  # Simulate synced blockchain data inside knots/
  mkdir -p "${un_dir}/knots/blocks"
  printf 'chainstate-sentinel\n' > "${un_dir}/knots/blocks/blk00000.dat"

  # Default uninstall must remove services/configs/binaries while PRESERVING knots/
  ARC_SERVICE_NO_ACTIVATE=1 ARC_TEST_UNAME_S="Linux" ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${un_dir}/bin/arc-node" --config-dir "$un_dir" uninstall
  [ "$status" -eq 0 ]
  [ ! -e "${unit_dir}/arc-knots.service" ]
  [ ! -e "${unit_dir}/arc-ratum-gateway.service" ]
  [ ! -e "${un_dir}/config/datum_gateway_config.json" ]
  [ ! -e "${un_dir}/bin/arc-node" ]
  [ -f "${un_dir}/knots/blocks/blk00000.dat" ]

  # --purge-data without --yes in non-interactive mode must refuse and preserve knots/
  ARC_SERVICE_NO_ACTIVATE=1 ARC_TEST_UNAME_S="Linux" ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${REPO_ROOT}/bin/arc-node" --config-dir "$un_dir" uninstall --purge-data
  [ "$status" -ne 0 ]
  [ -f "${un_dir}/knots/blocks/blk00000.dat" ]

  # --purge-data --yes removes knots/
  ARC_SERVICE_NO_ACTIVATE=1 ARC_TEST_UNAME_S="Linux" ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${REPO_ROOT}/bin/arc-node" --config-dir "$un_dir" uninstall --purge-data --yes
  [ "$status" -eq 0 ]
  [ ! -e "${un_dir}/knots" ]
}

# --- Milestone M2 Security Hardening Regressions ---

@test "arc-node: uninstall refuses /, \$HOME, relative paths, .. traversal, and non-ArcXBT dirs" {
  local random_dir="${TEST_TMP}/unrelated-user-docs"
  mkdir -p "${random_dir}/config"
  printf 'precious\n' > "${random_dir}/config/notes.txt"

  for bad_dir in "/" "$HOME" "." "relative/path" "${TEST_TMP}/../escape" "$random_dir"; do
    ARC_SERVICE_NO_ACTIVATE=1 \
      run "${REPO_ROOT}/bin/arc-node" --config-dir "$bad_dir" uninstall --purge-data --yes
    [ "$status" -ne 0 ]
  done

  # Unrelated directory must remain untouched
  [ -f "${random_dir}/config/notes.txt" ]
}

@test "service.sh: arc_configure_shell_path preserves 0600 mode and symlinked dotfiles" {
  local dot_home="${TEST_TMP}/dot-home"
  local dot_repo="${TEST_TMP}/dotfiles-repo"
  mkdir -p "$dot_home" "$dot_repo"

  printf '# private zshrc\n' > "${dot_repo}/zshrc"
  chmod 0600 "${dot_repo}/zshrc"
  ln -s "${dot_repo}/zshrc" "${dot_home}/.zshrc"

  ARC_TEST_UNAME_S="Darwin" ARC_SHELL_HOME="$dot_home" arc_configure_shell_path "${dot_home}/.arcxbt/bin"

  # Symlink must still be a symlink and target must keep 0600 permissions
  [ -L "${dot_home}/.zshrc" ]
  [ "$(file_mode "${dot_repo}/zshrc")" = "600" ]
  grep -Fq "# Added by arc-node-installer" "${dot_repo}/zshrc"
}

@test "arc-node: switch-pool preserves api.admin_password when jq is unavailable" {
  local nojq_dir="${TEST_TMP}/nojq-sp"
  local nojq_bin="${TEST_TMP}/nojq-path"
  mkdir -p "$nojq_bin"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$nojq_dir" --address "$VALID_P2WPKH" --worker nojq-rig >/dev/null

  local orig_pw
  orig_pw="$(jq -r '.api.admin_password' "${nojq_dir}/config/datum_gateway_config.json")"

  # Build a minimal PATH without jq (symlinking standard POSIX tools)
  local tool
  for tool in bash sh awk sed grep tr rm mv cp chmod mkdir mktemp dirname basename cat stat uname openssl od dd; do
    local tpath
    tpath="$(command -v "$tool" 2>/dev/null || true)"
    [ -n "$tpath" ] && ln -sf "$tpath" "${nojq_bin}/${tool}"
  done

  PATH="$nojq_bin" run "${nojq_dir}/bin/arc-node" --config-dir "$nojq_dir" switch-pool solo --no-restart
  [ "$status" -eq 0 ]
  jq -e --arg pw "$orig_pw" '
    .datum.pooled_mining_only == false and
    .api.admin_password == $pw and
    .api.listen_addr == "127.0.0.1" and
    .api.miner_listen_addr == "127.0.0.1"
  ' "${nojq_dir}/config/datum_gateway_config.json" >/dev/null
}



