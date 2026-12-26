---
title: Arc Node Installer — Implementation Plan & Multi-Agent Handoff
version: 1.0.0
status: ready-for-execution
repository: https://github.com/johanf11/arc-node-installer
companion_spec: DESIGN_AND_ARCHITECTURE.md
last_updated: 2026-12-26
---

# Arc Node Installer — Implementation Plan (`v1.0.0`)

This plan turns [`DESIGN_AND_ARCHITECTURE.md`](DESIGN_AND_ARCHITECTURE.md) into ordered engineering milestones, exact module contracts, QA acceptance gates, and a copy-pasteable handoff prompt for any human developer or AI coding agent working on [`johanf11/arc-node-installer`](https://github.com/johanf11/arc-node-installer).

---

## 1. Milestone Roadmap (`M0` – `M6`)

| Milestone | Scope | Key Deliverables | Exit Gate |
| :--- | :--- | :--- | :--- |
| **M0 · Repository Foundation** *(Done in this phase)* | Create standalone public MIT repo `johanf11/arc-node-installer` with canonical docs, configs, and agent rules | `docs/DESIGN_AND_ARCHITECTURE.md`, `docs/IMPLEMENTATION_PLAN.md`, `AGENTS.md`, `README.md`, `LICENSE`, `THIRD_PARTY_NOTICES.md`, `SECURITY.md`, `config/pools.json`, `config/datum_gateway_config.example.json` | Public repo live on `main`; `jq` validates JSON configs; docs aligned on all 8 ADRs |
| **M1 · Core Installer & Libraries** | Build Bash 3.2+-compatible modular installer and unit tests | `lib/address.sh`, `lib/hardware.sh`, `lib/checksums.sh`, `lib/config_gen.sh`, `install.sh`, `tests/install.bats`, `tests/verify_config.sh` | `shellcheck -S warning` clean; `bats` passes on Ubuntu & macOS; generated JSON accepted by `ratum-gateway v0.1.74` |
| **M2 · `arc-node` CLI & Supervision** | Build service managers and day-2 user commands | `lib/service.sh`, `bin/arc-node` (`status`, `rental-card`, `verify`, `watch`, `switch-pool`, `logs`, `start`/`stop`/`restart`, `update`, `uninstall`), `AI-SETUP-PROMPT.md`, `docs/SPOT_HASH_GUIDE.md` | G1, G2, G3, G6 passing in clean-room macOS & Linux VMs |
| **M3 · Spot-Hash Tunnel & Vercel Loop** | Wire 3-tier NAT reachability and live share check | `lib/tunnel.sh` (outbound L4 TCP bridge + external port probe), `arc-node watch` polling `127.0.0.1:8000` + Vercel `/api/stats?miner=<ADDR>`, Before-You-Rent benchmark card | G4 & G5 mock E2E passing; external TCP reachability verified |
| **M4 · Bundler, CI/CD & Signed Releases** | Single-file release asset pipeline & verification hashes | `scripts/bundle.sh` (inlines `lib/*.sh` into single `dist/install.sh`), `.github/workflows/ci.yml` (`shellcheck` + `bats` matrix), `.github/workflows/release.yml` (`BLAKE2BSUMS`, `BLAKE2BSUMS.asc`, `checksums.json` with `blake2b_256` primary + secondary `SHA256SUMS`/`sha256` fallback for stock macOS) | Tagged `v1.0.0` release live with single-command `curl` URL verified |
| **M5 · Cross-Repo Sync & 100 TH/s PoC** | Connect `Arc_Mining_MVP` (Vercel) & `arcxbt.ai.studio`, run real mainnet test | Real AWS `ratum-prime` pubkey pinned in `config/pools.json`; `Arc_Mining_MVP` migrates to `bc1q`/`bc1p`/`1`/`3` + `ratum-prime` `/stats.json` adapter; `arcxbt.ai.studio` switches to `arc-node-installer` release; 10–100 TH/s MRR `Blake2B` PoC with optional `0.5%` `~charity` split | Live shares confirmed on `https://pool-server.vercel.app/?miner=<ADDR>` in `< 60s`; maturity countdown asserted `height + 25920` |
| **M6 · Phase 2 Native Packaging** | Native Mac, Windows PC & Linux installers | `docs/PHASE2_NATIVE_ROADMAP.md`, Windows `install.ps1` + signed `.msi`, macOS notarized `.dmg` + Homebrew tap, Linux `.deb`/`.rpm`/AppImage, StartOS `.s9pk` & Umbrel packages | Native installs pass G1–G6 without WSL2 or Gatekeeper prompts |

---

## 2. Exact File & Module API Contracts (`M1` – `M4`)

Every library file under `lib/` MUST be `#!/usr/bin/env bash` compatible with **Bash 3.2.57+** (stock macOS `/bin/bash`), avoid `declare -A`, `${var,,}` / `${var^^}` (use `tr '[:upper:]' '[:lower:]'`), `mapfile` / `readarray`, `|&`, unsafe empty-array expansions under `set -u` (`"${arr[@]+"${arr[@]}"}"`), and GNU-only flags (`sed -i`, `readlink -f`, `grep -P`, `tar --wildcards`, `timeout`), and be safe to `source` without side effects.

### 2.1 `lib/address.sh`
- **Exports:**
  - `arc_check_not_secret <input>` — Returns non-zero with redacted error message (never printing `<input>`) if `<input>` matches WIF (`^[5KL][1-9A-HJ-NP-Za-km-z]{50,51}$`), extended private keys (`^(xprv|yprv|zprv|tprv)`), 64-char hex, or `>= 12` whitespace-separated words.
  - `arc_validate_address <input> [--allow-legacy-xbt-prefix]` — Validates BIP-173 Bech32 (`bc1q...`, witness v0, 20 or 32 bytes), BIP-350 Bech32m (`bc1p...`, witness v1, 32 bytes), Base58Check P2PKH (`1...`, `0x00`), and P2SH (`3...`, `0x05`). Must **never** trigger Apple's Xcode CLT `python3` install dialog on a fresh Mac: implement checksums in pure preinstalled POSIX tools (`awk`, `openssl`, `xxd`, `bc`/`shasum`), OR guard `python3` strictly behind `xcode-select -p >/dev/null 2>&1` on macOS with a pure-POSIX fallback. Rejects witness v2+, pay-to-anchor, testnet prefixes, and `xbt1...` unless `--allow-legacy-xbt-prefix` is passed. Returns `0` and prints normalized address type (`p2wpkh`, `p2wsh`, `p2tr`, `p2pkh`, `p2sh`, or `legacy-xbt-mock`).
  - `arc_sanitize_worker <raw>` — Strips invalid characters to `[A-Za-z0-9._-]`, max length `48`, defaults to sanitized hostname.

### 2.2 `lib/hardware.sh`
- **Exports:**
  - `arc_detect_platform` — Sets `ARC_OS` (`macos` | `linux`), `ARC_ARCH` (`arm64` | `x86_64`), `ARC_IS_WSL` (`true` | `false`), `ARC_DISTRO`, `ARC_CPU_BRAND` (`sysctl -n machdep.cpu.brand_string` on macOS), `ARC_CPU_CORES` (`sysctl -n hw.ncpu` on macOS / `nproc` on Linux), `ARC_RAM_MB` (`sysctl -n hw.memsize` on macOS / `/proc/meminfo` on Linux), `ARC_DISK_FREE_GB` (`df -Pk "$HOME"`), `ARC_HAS_BATTERY` (`pmset -g batt` on macOS).
  - `arc_select_profile <mode> [override_prune_mb]` — Sets `ARC_PROFILE_NAME`, `ARC_PRUNE_MB`, `ARC_DBCACHE_MB`, `ARC_PAR`, `ARC_MAXMEMPOOL_MB`, `ARC_MAXCONNECTIONS`, `ARC_TXINDEX` (`0` whenever `ARC_PRUNE_MB > 0`), `ARC_BLOCKMAXWEIGHT=785000`, `ARC_BLOCKRESERVEDWEIGHT=66000`.
  - `arc_detect_lan_ip` — Returns primary private IPv4 (`ipconfig getifaddr en0` / `en1` on macOS; `ip route get 1.1.1.1` on Linux) or `127.0.0.1` fallback.
  - `arc_check_preflight` — Verifies `curl`, `tar`, SHA-256 tool (`shasum` or `sha256sum`), and minimum free disk (`>= 12 GB` for laptop pruned mode; warns cleanly if `--dry-run`).

### 2.3 `lib/checksums.sh`
- **Exports:**
  - `ARC_KNOTS_VERSION="29.4.3.knots20260508"`
  - `ARC_RATUM_VERSION="0.1.74"`
  - `arc_knots_asset <os> <arch>` — Prints `<url> <filename> <sha256>` using the exact verified table in `docs/DESIGN_AND_ARCHITECTURE.md` §5.1.
  - `arc_ratum_asset <os> <arch>` — Prints `<url> <filename> <sha256>` using the exact verified table in `docs/DESIGN_AND_ARCHITECTURE.md` §5.1.
  - `arc_download_and_verify <url> <filename> <expected_sha256> <dest_dir>` — Downloads into `mktemp -d "${TMPDIR:-/tmp}/arcxbt.XXXXXX"`, verifies SHA-256 cleanly across macOS (`shasum -a 256`) and Linux (`sha256sum`), extracts with `bsdtar`-safe logic (extract to temp dir and locate binaries — never GNU `tar --wildcards`), aborts with exit `1` on mismatch, cleans temp directory on `EXIT`/`ERR`.
  - `arc_prepare_macos_binary <binary_path>` — On `Darwin` `arm64`, strips `com.apple.quarantine` (`xattr -dr com.apple.quarantine` if present), verifies executable signature/launch (`--version`), and runs ad-hoc `codesign --force --sign -` only if unsigned/invalid so Apple Silicon M4 never kills `ratum-gateway` with `SIGKILL (Code Signature Invalid)`.
  - `arc_verify_knots_gpg <sha256sums_file> <sig_file>` — Optional non-fatal check if `gpg` and pinned maintainer keys are present.

### 2.4 `lib/config_gen.sh`
- **Exports:**
  - `arc_vardiff_for_tier <tier> <hash_source>` — Maps `starter`/`small`/`medium`/`large` (`512` for local GPU test, `4096`, `65536`, `262144`, `8388608`) and outputs `ARC_VARDIFF_MIN` + `ARC_MRR_PASSWORD_HINT`.
  - `arc_write_bitcoin_conf <output_path>` — Writes `0600` loopback-only `bitcoin.conf` resolving `command -v curl` dynamically for `blocknotify` (`http://127.0.0.1:7152/NOTIFY`). Omits `txindex=1` whenever `ARC_PRUNE_MB > 0`.
  - `arc_write_gateway_config <output_path>` — Writes `0600` `datum_gateway_config.json` conforming strictly to `iohzrd/ratum` `v0.1.74` `gateway/src/config.rs`, generating random 24-byte hex `api.admin_password`, binding `api` & `miner_listen` strictly to `127.0.0.1`, setting `stratum.require_address_username: true`, and configuring optional `stratum.username_modifiers.charity` (`0.005`) when `--enable-charity-split` is passed.
  - `arc_write_state_env <output_path>` — Writes `0600` `~/.arcxbt/config/state.env` recording mode, address, worker, hash source/tier, tunnel details, dashboard URL, and installed versions.
  - `arc_validate_pool_pubkey <pool_mode> <pubkey>` — Refuses live pooled launch if `pool_pubkey` equals `REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY` (or fails `^[0-9a-fA-F]{128}$`) unless `--dry-run` or `pool_mode=solo`.

### 2.5 `lib/service.sh`
- **Exports:**
  - `arc_install_services <mode> <config_dir> <enable_tunnel>` — Writes `launchd` plists (`~/Library/LaunchAgents/com.arcxbt.*.plist` with `<key>ProcessType</key><string>Background</string>` and `<key>LowPriorityIO</key><true/>` on `com.arcxbt.knots.plist` for quiet M4 Efficiency-core sync) on macOS local mode, `systemd --user` units on Linux local mode, or system `systemd` units + UFW rules (`allow 22/tcp`, `allow 23334/tcp`, `deny 8332/tcp`, `deny 7152/tcp`, `deny 8000/tcp`) on `--mode vps`.
  - `arc_configure_shell_path` — Offers/writes PATH entries for `$HOME/.arcxbt/bin` (and `$HOME/.local/bin`) in `~/.zshrc` / `~/.zprofile` on macOS and `~/.bashrc` on Linux.
  - `arc_service_action <start|stop|restart|status|remove> [knots|gateway|tunnel|all]` — Unified wrapper across `launchctl` and `systemctl`.

### 2.6 `lib/tunnel.sh`
- **Exports:**
  - `arc_configure_tunnel <tunnel_mode> <custom_endpoint>` — Handles `auto` (downloads verified static L4 TCP bridge client into `~/.arcxbt/bin/arc-tunnel`), `custom` (records host:port), or `none`.
  - `arc_probe_stratum_local <host> <port>` — Lightweight Python/nc JSON-RPC `mining.subscribe` check returning `0` when gateway responds (guarding `python3` behind `xcode-select -p` on macOS or preferring `nc`).
  - `arc_probe_tcp_external <host> <port>` — Checks reachability via pool probe endpoint (or direct connect fallback) before printing the Spot Hash Order Card.

### 2.7 `install.sh`, `bin/arc-node`, and `scripts/bundle.sh`
- `install.sh`: Parses CLI flags (or runs 5-step interactive wizard if TTY + no `--non-interactive`), invokes `lib/*.sh`, installs `bin/arc-node`, runs Stages 1–3 pre-spend flight check, prints Spot Hash Order Card + Before-You-Rent guardrails, and offers `arc-node watch`.
- `bin/arc-node`: Standalone installed CLI exposing `status`, `rental-card`, `verify`, `watch`, `switch-pool`, `logs`, `start`, `stop`, `restart`, `update`, and `uninstall [--purge-data]`.
- `scripts/bundle.sh`: Deterministically concatenates `lib/*.sh` and `install.sh` (stripping duplicate headers/source lines) into `dist/install.sh` + writes **`dist/BLAKE2BSUMS` (`b2sum -l 256` primary)**, secondary `dist/SHA256SUMS` (for stock macOS fallback lacking `b2sum`), and `dist/checksums.json` (`blake2b_256` primary, `sha256` secondary fallback) for GitHub Releases, `arcxbt.ai.studio`, and Vercel consumption.

---

## 3. QA Acceptance Matrix (`G1` – `G6`) & Verification Commands

| Gate | Test Scope | Pass Criteria |
| :--- | :--- | :--- |
| **G1 · Clean-Room Install (+ M4 Mac Smoke Test)** | `curl ... \| bash` (or `bash install.sh --dry-run`) on fresh **Apple Silicon M4 macOS `arm64`**, Intel macOS `x86_64`, Ubuntu 24.04 `x86_64`, Debian `arm64` | Zero Docker/Rust/sudo/Xcode-CLT popup required in local mode; exits `0`; SHA-256 verified before extract; `xattr`/`codesign` clean on M4 `arm64`; services supervised cleanly (`ProcessType=Background` on macOS). |
| **G2 · Security & Address Audit** | Bad checksum `bc1q`, `xbt1...`, 12-word seed, WIF key, 64-hex key; `ss -ltnp` / `lsof -iTCP` port check | All invalid/secret inputs rejected without echoing or logging; `8332`, `7152`, `8000` bound **strictly to `127.0.0.1`**. |
| **G3 · Real `ratum-gateway` Boot** | Execute `ratum-gateway v0.1.74 -c datum_gateway_config.json` against Knots `29.4.3.knots20260508` | Zero schema/parse errors; authenticates via `.cookie`; serves `/stats.json` on `127.0.0.1:7152`. |
| **G4 · Blake2b Template & Split** | Check `getblocktemplate` + `/stats.json` coinbaser outputs (plus `--enable-charity-split` `0.5%` test) | v2 (164-byte) Blake2b header; `blockmaxweight=785000`; `blockreservedweight=66000`; valid payout splits. |
| **G5 · Live Spot-Hash E2E** | Point 10–100 TH/s MiningRigRentals (`Blake2B`) rental at Spot Hash Order Card endpoint | Shares accepted locally, forwarded over DATUM `23335`, visible in `< 60s` on `https://pool-server.vercel.app/?miner=<ADDR>` and `arc-node watch`. |
| **G6 · Zero Lock-In & Uninstall** | `arc-node switch-pool solo` → verify solo template → `switch-pool arc` → `uninstall` | Clean pool swap without recompilation; zero orphan processes after uninstall; chainstate preserved unless `--purge-data`. |

**Required CI & Local Checks:**
```bash
shellcheck -S warning install.sh bin/arc-node lib/*.sh scripts/*.sh tests/*.sh
bats tests/install.bats
jq . config/pools.json config/datum_gateway_config.example.json
bash tests/verify_config.sh
bash scripts/bundle.sh && (cd dist && b2sum -l 256 -c BLAKE2BSUMS && sha256sum -c SHA256SUMS)
```

---

## 4. Focused Sprint Session Playbook (One Clean Session Per Block)

Keep the planning conversation separate from execution by starting **one fresh conversation per sprint** in the project workspace (which mounts `johanf11/arc-node-installer`).

| Sprint | Milestone | Scope | Primary Verification |
| :--- | :--- | :--- | :--- |
| **Sprint 1** | **M1** | `lib/address.sh`, `lib/hardware.sh`, `lib/checksums.sh`, `lib/config_gen.sh`, `install.sh`, `tests/install.bats`, `tests/verify_config.sh` (M4 Mac Bash 3.2+ ready) | `shellcheck -S warning`, `bats`, `jq`, M4 Mac `--dry-run` + binary checksum smoke test |
| **Sprint 2** | **M2** | `lib/service.sh`, `bin/arc-node`, `AI-SETUP-PROMPT.md`, `docs/SPOT_HASH_GUIDE.md` (`launchd` Background/LowPriorityIO + `zsh` PATH + `systemd`) | G1, G2, G3, G6 on M4 Mac & Linux |
| **Sprint 3** | **M3** | `lib/tunnel.sh`, `arc-node watch`, Before-You-Rent economics card, live Vercel `/api/stats?miner=<ADDR>` check | G4 & G5 mock E2E + external TCP probe |
| **Sprint 4** | **M4** | `scripts/bundle.sh`, `.github/workflows/ci.yml` (`ubuntu-latest` + `macos-latest`), `.github/workflows/release.yml`, tag `v1.0.0` | Bundled `dist/install.sh` + **`BLAKE2BSUMS`** (+ secondary `SHA256SUMS`) + CI green |
| **Sprint 5** | **M5** | Cross-repo sync (`johanf11/Arc_Mining_MVP` Vercel site + `arcxbt.ai.studio`), real AWS `ratum-prime` pubkey, `100 TH/s` MRR `Blake2B` PoC | Live share confirmation `< 60s` + `height + 25920` maturity check |

### Sprint 1 Kickoff Prompt (M1 — Apple Silicon M4 Mac Ready)

Paste this into a **New Conversation** to start Sprint 1 cleanly:

```markdown
Sprint 1 Build Session — Implement Milestone M1 of `johanf11/arc-node-installer`.

Read these files first before writing any code:
1. `AGENTS.md`
2. `docs/DESIGN_AND_ARCHITECTURE.md`
3. `docs/IMPLEMENTATION_PLAN.md`

Scope for THIS sprint ONLY (do not build M2–M5 yet, do not touch `johanf11/Arc_Mining_MVP`):
- `lib/address.sh` (BIP-173/350 Bech32/Bech32m + Base58Check validation + redacted secret rejection; NO unguarded `/usr/bin/python3` Xcode CLT popup on macOS)
- `lib/hardware.sh` (Apple Silicon M4 `arm64`, Intel macOS, Linux/WSL2 detection using `sysctl`, `df -Pk`, `pmset -g batt`, `ipconfig getifaddr`)
- `lib/checksums.sh` (exact pinned `29.4.3.knots20260508` + `iohzrd/ratum` `v0.1.74` SHA-256 table, `bsdtar`-safe temp extraction, `shasum -a 256` / `sha256sum`, `xattr` quarantine strip + conditional `codesign --force --sign -` on macOS `arm64`)
- `lib/config_gen.sh` (`0600` `bitcoin.conf` with `blockmaxweight=785000`, `blockreservedweight=66000`, loopback RPC `127.0.0.1:8332`, no `txindex=1` when pruned; `0600` `datum_gateway_config.json` matching `iohzrd/ratum` `gateway/src/config.rs` verbatim; pool pubkey placeholder guard)
- `install.sh` (Bash 3.2.57+ clean flags + 5-step interactive wizard + `--dry-run` + `--no-launch`)
- `tests/install.bats` and `tests/verify_config.sh`

Hard rules:
- Stock macOS `/bin/bash` 3.2.57 compatible: no `declare -A`, no `${var,,}`/`${var^^}`, no `mapfile`/`readarray`, no `|&`, safe `"${arr[@]+"${arr[@]}"}"` under `set -u`, no GNU `tar --wildcards`/`sed -i`/`readlink -f`/`grep -P`/`timeout`.
- Never log or echo rejected private keys, WIFs, `xprv`s, 64-hex keys, or seed phrases.
- Never reference incompatible SHA-256 Knots/OCEAN Docker images, NiceHash, Bitaxe/S19/S21, or `gateway.toml`.

Verify before committing & pushing to `johanf11/arc-node-installer` (`main`):
1. `shellcheck -S warning install.sh lib/*.sh tests/*.sh`
2. `bats tests/install.bats`
3. `jq . config/pools.json config/datum_gateway_config.example.json`
4. `bash tests/verify_config.sh`
5. `bash install.sh --dry-run --address bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4 --worker m4-macbook`
End with exact copy-paste test commands I can run directly on my M4 Mac.
```

### General Multi-Agent Handoff Prompt (`M1` – `M4`)

Share this prompt with **any** external coding agent (Claude Code, Cursor, Codex, Gemini, or Google AI Studio) alongside `johanf11/arc-node-installer`:

```markdown
You are implementing Milestone M1–M4 of `https://github.com/johanf11/arc-node-installer`
(open-source sovereign XBT Blake2b-256 Bitcoin Knots 29.4.3+ & DATUM `ratum-gateway`
shell installer for Arc Mining Pool, including Apple Silicon M4 macOS support).

Read these three repository files FIRST before writing any code:
1. `AGENTS.md` (hard invariants, pinned SHA-256s, M4 macOS rules, test commands)
2. `docs/DESIGN_AND_ARCHITECTURE.md` (ADRs, exact config schemas, UX, security)
3. `docs/IMPLEMENTATION_PLAN.md` (module API contracts, M1–M6 roadmap, gates G1–G6)

Non-negotiable engineering rules:
- Bash 3.2.57+ compatible (stock macOS `/bin/bash`): no `declare -A`, no `${var,,}`/`${var^^}`,
  no `mapfile`/`readarray`, no `|&`, no GNU-only `sed -i` / `grep -P` / `tar --wildcards` / `timeout`.
- Zero Xcode CLT `python3` popup on fresh macOS: use pure POSIX checksums or guard behind `xcode-select -p`.
- Download ONLY pinned `29.4.3.knots20260508` and `iohzrd/ratum` `v0.1.74` archives verified
  against embedded SHA-256 sums before extraction; strip quarantine and conditionally ad-hoc sign on macOS `arm64`.
- Generate `datum_gateway_config.json` matching `iohzrd/ratum` `gateway/src/config.rs` verbatim
  (never generate `gateway.toml`).
- Validate Bitcoin mainnet addresses (`bc1q`, `bc1p`, `1`, `3`) with full checksums and reject
  WIF/`xprv`/64-hex/seed phrases without echoing or logging them.
- Bind Knots JSON-RPC (`127.0.0.1:8332`) and gateway APIs (`127.0.0.1:7152`, `127.0.0.1:8000`)
  strictly to loopback. Never emit `txindex=1` when `prune > 0`.
- Standardize spot-hash docs on MiningRigRentals (`Blake2B`), TideHash, and RouteHash (never
  NiceHash or SHA-256 Bitaxe/S19/S21).
- Refuse live pooled launch if `datum.pool_pubkey` is still the `REPLACE_WITH_...` placeholder.
- Keep `johanf11/Arc_Mining_MVP` untouched while building inside `johanf11/arc-node-installer`.

Run before finishing each milestone:
- `shellcheck -S warning install.sh bin/arc-node lib/*.sh scripts/*.sh tests/*.sh`
- `bats tests/install.bats`
- `jq . config/pools.json config/datum_gateway_config.example.json`
```
