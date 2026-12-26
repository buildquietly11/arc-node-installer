# Third-Party Notices

This repository (`johanf11/arc-node-installer`) is licensed under the [MIT License](LICENSE).

At install time, the installer does **not** redistribute or bundle binary executables in git. Instead, it downloads unmodified, SHA-256-verified upstream release archives directly from their official publishers. Those upstream binaries remain governed by their respective open-source licenses:

## 1. Bitcoin Knots (`29.4.3.knots20260508`, Blake2b-256)

- **Source / Downloads**: <https://bitcoinknots.org/files/29.x/29.4.3.knots20260508/>
- **License**: MIT License
- **Role**: Local validating pruned node providing loopback JSON-RPC (`127.0.0.1:8332`) and Blake2b-256 block templates enforcing `blockmaxweight=785000` and the `25,920`-block Coinbase Maturity Period active from block `979,919`.

## 2. RATUM (`iohzrd/ratum` `v0.1.74` — `ratum-gateway`)

- **Source / Releases**: <https://github.com/iohzrd/ratum/releases/tag/v0.1.74>
- **License**: GNU Affero General Public License v3.0 (AGPL-3.0)
- **Role**: Blake2b-compatible DATUM client gateway bridging local Bitcoin Knots templates to Stratum V1 (Siacoin dialect) and upstream DATUM v3 pools.
- **Note**: Because `johanf11/arc-node-installer` fetches unmodified upstream `iohzrd/ratum` binaries (and does not statically or dynamically link them into installer code), MIT and AGPL-3.0 remain cleanly separated. Any future modified Arc fork of `ratum-prime` or `ratum-gateway` must be published publicly under AGPL-3.0 with full corresponding source.
