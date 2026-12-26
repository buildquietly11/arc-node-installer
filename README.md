# Arc Node Installer (`arc-node-installer`)

**Open-source, novice-friendly terminal installer for a sovereign XBT (Blake2b-256) Bitcoin Knots `29.4.3+` node and local DATUM gateway (`ratum-gateway`) connected to Arc Mining Pool.**

> *Your node is the new bank. Your block is the new ledger.* — Mine. Earn. Decentralize.

---

## Status

**Phase:** M0 Foundation Complete (Architecture, Plan, Agent Contract & Canonical Schemas)  
Next milestones (M1–M4) implement the bundled `install.sh` and `arc-node` CLI according to the specification below.

## Documentation & Multi-Agent Handoff

| Document | Purpose |
| :--- | :--- |
| [`docs/DESIGN_AND_ARCHITECTURE.md`](docs/DESIGN_AND_ARCHITECTURE.md) | Complete v1.0.0 Design & Architecture Spec (ADRs, discrepancy audit, Mermaid diagrams, novice UX, verified SHA-256 pins, exact `bitcoin.conf` & `datum_gateway_config.json` schemas, security model, Phase 2 roadmap). |
| [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) | Milestone roadmap (`M0`–`M6`), exact `lib/*.sh` API contracts, acceptance gates (`G1`–`G6`), and a copy-pasteable Multi-Agent Handoff Prompt. |
| [`AGENTS.md`](AGENTS.md) | Concise engineering rules and hard protocol/security invariants for AI coding agents. |
| [`SECURITY.md`](SECURITY.md) | Zero-key guarantees, loopback isolation, checksum/GPG verification, and disclosure policy. |
| [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) | Upstream licensing notices for Bitcoin Knots (MIT) and `iohzrd/ratum` (AGPL-3.0). |

## Planned One-Line Quickstart (Available at `v1.0.0` Release)

```bash
# Direct verifiable GitHub Release (no Docker, Rust, or sudo required in local mode)
curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/install.sh | bash
```

Optional branded alias (configured as a `302` redirect to the pinned GitHub Release tag):

```bash
curl -fsSL https://get.arcxbt.com/install.sh | bash
```

## Verify Before Executing (Planned at `v1.0.0` Release)

```bash
curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/install.sh -o install.sh
curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/BLAKE2BSUMS -o BLAKE2BSUMS
b2sum -l 256 -c BLAKE2BSUMS --ignore-missing   # primary BLAKE2b-256 integrity check

# Stock macOS fallback (when b2sum is not preinstalled):
curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/SHA256SUMS -o SHA256SUMS
shasum -a 256 -c SHA256SUMS --ignore-missing
```

## Key Guarantees

- **Zero Private Keys**: Accepts only public Bitcoin BLAKE2b mainnet receiving addresses (`bc1q...`, `bc1p...`, `1...`, `3...`) with full checksum verification. Never asks for or logs private keys or seed phrases.
- **Native Blake2b-256 Stack**: Pins verified **Bitcoin Knots `29.4.3.knots20260508`** and **`iohzrd/ratum` `v0.1.74` (`ratum-gateway`)** binaries—never incompatible SHA-256 mining images. Release integrity leads with **`BLAKE2b-256` (`BLAKE2BSUMS`)**, keeping `SHA-256` strictly secondary for upstream archive manifests and stock macOS compatibility.
- **Loopback Isolation**: Binds JSON-RPC (`127.0.0.1:8332`) and gateway APIs (`127.0.0.1:7152`, `127.0.0.1:8000`) strictly to loopback with ephemeral `.cookie` authentication.
- **Zero Lock-In**: Defaults to **Arc Mining Pool** (`datum.arcxbt.com:23335`, `0.5%` flat fee) while keeping alternative pools and solo mode one command away (`arc-node switch-pool`).
- **Live Verification**: Prints a Before-You-Rent benchmark card for **MiningRigRentals (`Blake2B`), TideHash, RouteHash**, and local Blake2b ASICs, and verifies accepted shares live on [`https://pool-server.vercel.app`](https://pool-server.vercel.app).

## Config Templates

- [`config/pools.json`](config/pools.json) — Canonical Arc Mining Pool default plus zero-lock-in Convoy and Solo profiles.
- [`config/datum_gateway_config.example.json`](config/datum_gateway_config.example.json) — Reference `ratum-gateway` `v0.1.74` configuration matching `gateway/src/config.rs`.

## Verify Configs Locally

```bash
jq . config/pools.json config/datum_gateway_config.example.json
```

## License

This repository's installer scripts, configs, tests, and documentation are released under the [MIT License](LICENSE). Runtime-downloaded binaries retain their upstream licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
