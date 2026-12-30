# Security Policy (`buildquietly11/arc-node-installer`)

## Core Security Invariants

1. **Zero Private Key Access**
   - This installer **never** asks for, accepts, imports, reads, or transmits private keys, WIF strings, extended private keys (`xprv`/`yprv`/`zprv`/`tprv`), raw 64-hex keys, `wallet.dat` files, or seed phrases.
   - Only public Bitcoin BLAKE2b mainnet receiving addresses (`bc1q...`, `bc1p...`, `1...`, `3...`) are accepted after full checksum verification. Secret-like inputs are rejected immediately without echoing or logging.

2. **Strict Loopback Network Isolation**
   - Bitcoin Knots JSON-RPC (`8332/tcp`) binds strictly to `127.0.0.1` using ephemeral `.cookie` authentication.
   - `ratum-gateway` admin/status API (`7152/tcp`) and miner lookup API (`8000/tcp`) bind strictly to `127.0.0.1`.
   - In `--mode vps`, UFW allows only SSH (`22/tcp`) and Stratum (`23334/tcp`), explicitly denying `8332/tcp`, `7152/tcp`, and `8000/tcp`.

3. **Supply-Chain Verification**
   - ArcXBT release builds publish **`BLAKE2BSUMS` / `BLAKE2BSUMS.asc` (`BLAKE2b-256`) as the primary release integrity checksum** alongside `checksums.json` (`blake2b_256` primary, `sha256` secondary fallback for stock macOS hosts lacking `b2sum`).
   - All upstream archives (Bitcoin Knots `29.4.3.knots20260508` and `iohzrd/ratum` `v0.1.74`) are downloaded over HTTPS into an isolated `mktemp -d` directory and verified **strictly before extraction** against their pinned upstream publisher digests (`SHA-256` manifests published by Bitcoin Knots and `iohzrd/ratum`).
   - Any checksum mismatch aborts immediately with exit code `1` and removes temporary files.
   - Optional GPG signature verification (`BLAKE2BSUMS.asc` / upstream `SHA256SUMS.asc`) runs when `gpg` is installed.

4. **Least Privilege**
   - Local mode (`--mode local`) installs strictly inside `$HOME/.arcxbt/` (`0700` directories, `0600` config files) and never invokes `sudo`.
   - Cloud VPS mode (`--mode vps`) executes daemons under the unprivileged `arcnode` system user.

## Verify Before Executing

Rather than piping directly to `bash`, security-conscious operators can download, verify, and inspect the release script first:

```bash
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/install.sh -o install.sh
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/BLAKE2BSUMS -o BLAKE2BSUMS
b2sum -l 256 -c BLAKE2BSUMS --ignore-missing   # primary BLAKE2b-256 check (macOS w/ coreutils: brew install coreutils)

# Stock macOS fallback (when b2sum is not preinstalled):
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/SHA256SUMS -o SHA256SUMS
shasum -a 256 -c SHA256SUMS --ignore-missing

less install.sh
bash install.sh --dry-run
```

## Reporting a Vulnerability

Do **not** open public issues for security vulnerabilities, exploit details, private keys, or RPC cookies. Report privately using GitHub Security Advisories on [`buildquietly11/arc-node-installer`](https://github.com/buildquietly11/arc-node-installer/security/advisories/new).
