# Security Policy (`johanf11/arc-node-installer`)

## Core Security Invariants

1. **Zero Private Key Access**
   - This installer **never** asks for, accepts, imports, reads, or transmits private keys, WIF strings, extended private keys (`xprv`/`yprv`/`zprv`/`tprv`), raw 64-hex keys, `wallet.dat` files, or seed phrases.
   - Only public Bitcoin BLAKE2b mainnet receiving addresses (`bc1q...`, `bc1p...`, `1...`, `3...`) are accepted after full checksum verification. Secret-like inputs are rejected immediately without echoing or logging.

2. **Strict Loopback Network Isolation**
   - Bitcoin Knots JSON-RPC (`8332/tcp`) binds strictly to `127.0.0.1` using ephemeral `.cookie` authentication.
   - `ratum-gateway` admin/status API (`7152/tcp`) and miner lookup API (`8000/tcp`) bind strictly to `127.0.0.1`.
   - In `--mode vps`, UFW allows only SSH (`22/tcp`) and Stratum (`23334/tcp`), explicitly denying `8332/tcp`, `7152/tcp`, and `8000/tcp`.

3. **Supply-Chain Verification**
   - All upstream archives (Bitcoin Knots `29.4.3.knots20260508` and `iohzrd/ratum` `v0.1.74`) are downloaded over HTTPS into an isolated `mktemp -d` directory and verified against pinned SHA-256 digests **before extraction**.
   - Any checksum mismatch aborts immediately with exit code `1` and removes temporary files.
   - Optional GPG signature verification (`SHA256SUMS.asc`) runs when `gpg` is installed.
   - Release builds publish `SHA256SUMS`, `SHA256SUMS.asc`, and `checksums.json` alongside every tagged GitHub Release.

4. **Least Privilege**
   - Local mode (`--mode local`) installs strictly inside `$HOME/.arcxbt/` (`0700` directories, `0600` config files) and never invokes `sudo`.
   - Cloud VPS mode (`--mode vps`) executes daemons under the unprivileged `arcnode` system user.

## Verify Before Executing

Rather than piping directly to `bash`, security-conscious operators can download, verify, and inspect the release script first:

```bash
curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/install.sh -o install.sh
curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/SHA256SUMS -o SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing   # macOS: shasum -a 256 install.sh
less install.sh
bash install.sh --dry-run
```

## Reporting a Vulnerability

Do **not** open public issues for security vulnerabilities, exploit details, private keys, or RPC cookies. Report privately using GitHub Security Advisories on [`johanf11/arc-node-installer`](https://github.com/johanf11/arc-node-installer/security/advisories/new).
