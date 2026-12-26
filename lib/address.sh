#!/usr/bin/env bash
# lib/address.sh — Pure Bash 3.2 + POSIX cryptographic address validation
# (BIP-173 Bech32, BIP-350 Bech32m, Base58Check) and redacted secret rejection.
# Zero dependency on /usr/bin/python3 (no Xcode Command Line Tools popup on macOS).
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_ADDRESS_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_ADDRESS_LOADED=1

# Print lowercase 64-char SHA-256 hex digest of a printf '%b' octal byte string.
_arc_sha256_octal() {
  local oct_str="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%b' "$oct_str" | sha256sum | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  elif command -v shasum >/dev/null 2>&1; then
    printf '%b' "$oct_str" | shasum -a 256 | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  elif command -v openssl >/dev/null 2>&1; then
    printf '%b' "$oct_str" | openssl dgst -sha256 -binary | od -An -tx1 | tr -d ' \t\r\n' | tr '[:upper:]' '[:lower:]'
  else
    printf 'Address validation error: no SHA-256 tool found (need sha256sum, shasum, or openssl).\n' >&2
    return 1
  fi
}

_arc_bech32_char_val() {
  case "$1" in
    q) printf '0' ;;  p) printf '1' ;;  z) printf '2' ;;  r) printf '3' ;;
    y) printf '4' ;;  9) printf '5' ;;  x) printf '6' ;;  8) printf '7' ;;
    g) printf '8' ;;  f) printf '9' ;;  2) printf '10' ;; t) printf '11' ;;
    v) printf '12' ;; d) printf '13' ;; w) printf '14' ;; 0) printf '15' ;;
    s) printf '16' ;; 3) printf '17' ;; j) printf '18' ;; n) printf '19' ;;
    5) printf '20' ;; 4) printf '21' ;; k) printf '22' ;; h) printf '23' ;;
    c) printf '24' ;; e) printf '25' ;; 6) printf '26' ;; m) printf '27' ;;
    u) printf '28' ;; a) printf '29' ;; 7) printf '30' ;; l) printf '31' ;;
    *) return 1 ;;
  esac
}

_arc_base58_char_val() {
  case "$1" in
    1) printf '0' ;;  2) printf '1' ;;  3) printf '2' ;;  4) printf '3' ;;
    5) printf '4' ;;  6) printf '5' ;;  7) printf '6' ;;  8) printf '7' ;;
    9) printf '8' ;;  A) printf '9' ;;  B) printf '10' ;; C) printf '11' ;;
    D) printf '12' ;; E) printf '13' ;; F) printf '14' ;; G) printf '15' ;;
    H) printf '16' ;; J) printf '17' ;; K) printf '18' ;; L) printf '19' ;;
    M) printf '20' ;; N) printf '21' ;; P) printf '22' ;; Q) printf '23' ;;
    R) printf '24' ;; S) printf '25' ;; T) printf '26' ;; U) printf '27' ;;
    V) printf '28' ;; W) printf '29' ;; X) printf '30' ;; Y) printf '31' ;;
    Z) printf '32' ;; a) printf '33' ;; b) printf '34' ;; c) printf '35' ;;
    d) printf '36' ;; e) printf '37' ;; f) printf '38' ;; g) printf '39' ;;
    h) printf '40' ;; i) printf '41' ;; j) printf '42' ;; k) printf '43' ;;
    m) printf '44' ;; n) printf '45' ;; o) printf '46' ;; p) printf '47' ;;
    q) printf '48' ;; r) printf '49' ;; s) printf '50' ;; t) printf '51' ;;
    u) printf '52' ;; v) printf '53' ;; w) printf '54' ;; x) printf '55' ;;
    y) printf '56' ;; z) printf '57' ;;
    *) return 1 ;;
  esac
}

# Reject secret-like inputs WITHOUT ever echoing or logging the input value.
arc_check_not_secret() {
  local input="${1:-}"
  local word_count trimmed tokens noglob_was
  local kind=""
  local re_xprv='^(xprv|yprv|zprv|tprv|uprv|vprv|Yprv|Zprv|Uprv|Vprv)[1-9A-HJ-NP-Za-km-z]+$'
  local re_wif='^[5KL9c][1-9A-HJ-NP-Za-km-z]{50,51}$'
  local re_bip38='^6P[1-9A-HJ-NP-Za-km-z]{56}$'
  local re_hex64='^(0x|0X)?[0-9a-fA-F]{64}$'

  if [ -z "$input" ]; then
    return 0
  fi

  # Check PEM private key header without printing input.
  if LC_ALL=C printf '%s\n' "$input" | grep -q 'PRIVATE KEY'; then
    printf 'SECURITY WARNING: Input rejected (detected PEM private key material; input redacted and not logged).\n' >&2
    return 1
  fi

  # Count whitespace-separated words safely via awk (no glob expansion).
  word_count="$(LC_ALL=C printf '%s\n' "$input" | awk 'BEGIN{n=0} {n+=NF} END{print n}')"
  if [ "${word_count:-0}" -ge 12 ]; then
    printf 'SECURITY WARNING: Input rejected (looks like a recovery/seed phrase; input redacted and not logged).\n' >&2
    return 1
  fi

  # Inspect every non-empty whitespace-separated token across all lines so
  # leading blank lines or surrounding whitespace cannot bypass detection.
  # Keeps input strictly in memory (pipe + variable; no temp files, no argv).
  tokens="$(LC_ALL=C printf '%s\n' "$input" | awk '{for (i = 1; i <= NF; i++) print $i}')"

  local IFS
  IFS='
'
  case "$-" in *f*) noglob_was=1 ;; *) noglob_was=0 ;; esac
  set -f
  for trimmed in $tokens; do
    [ -n "$trimmed" ] || continue
    if [[ "$trimmed" =~ $re_xprv ]]; then
      kind="extended private key"
    elif [[ "$trimmed" =~ $re_wif ]]; then
      kind="WIF private key"
    elif [[ "$trimmed" =~ $re_bip38 ]]; then
      kind="encrypted BIP-38 private key"
    elif [[ "$trimmed" =~ $re_hex64 ]]; then
      kind="raw 64-hex private key"
    fi
    [ -z "$kind" ] || break
  done
  [ "$noglob_was" -eq 1 ] || set +f
  trimmed=""
  tokens=""

  if [ -n "$kind" ]; then
    printf 'SECURITY WARNING: Input rejected (detected %s; input redacted and not logged).\n' "$kind" >&2
    return 1
  fi

  return 0
}

_arc_validate_bech32() {
  local input="$1"
  local len lower upper data_part data_len
  local i ch val chk top b
  local witver payload_end acc bits prog_len
  local values=()
  local hrp_expanded=(3 3 0 2 3)

  len="${#input}"
  if [ "$len" -lt 9 ] || [ "$len" -gt 90 ]; then
    printf 'Invalid Bech32/Bech32m address length (must be 9..90 characters).\n' >&2
    return 1
  fi

  lower="$(LC_ALL=C printf '%s' "$input" | tr '[:upper:]' '[:lower:]')"
  upper="$(LC_ALL=C printf '%s' "$input" | tr '[:lower:]' '[:upper:]')"

  if [ "$input" != "$lower" ] && [ "$input" != "$upper" ]; then
    printf 'Invalid address: Bech32/Bech32m addresses cannot mix upper and lower case.\n' >&2
    return 1
  fi

  case "$lower" in
    bc1*) ;;
    *)
      printf 'Invalid address: unsupported Bech32 prefix (expected bc1q... or bc1p...).\n' >&2
      return 1
      ;;
  esac

  data_part="${lower#bc1}"
  data_len="${#data_part}"
  if [ "$data_len" -lt 6 ]; then
    printf 'Invalid address: Bech32/Bech32m data part is too short.\n' >&2
    return 1
  fi

  i=0
  while [ "$i" -lt "$data_len" ]; do
    ch="${data_part:$i:1}"
    val="$(_arc_bech32_char_val "$ch")" || {
      printf 'Invalid address: invalid Bech32/Bech32m character.\n' >&2
      return 1
    }
    values["$i"]="$val"
    i=$(( i + 1 ))
  done

  # BIP-173 / BIP-350 polymod over expanded HRP "bc" followed by 5-bit data+checksum.
  chk=1
  for val in "${hrp_expanded[@]}" "${values[@]+"${values[@]}"}"; do
    top=$(( chk >> 25 ))
    chk=$(( ((chk & 0x1ffffff) << 5) ^ val ))
    for b in 0 1 2 3 4; do
      if [ $(( (top >> b) & 1 )) -eq 1 ]; then
        case "$b" in
          0) chk=$(( chk ^ 0x3b6a57b2 )) ;;
          1) chk=$(( chk ^ 0x26508e6d )) ;;
          2) chk=$(( chk ^ 0x1ea119fa )) ;;
          3) chk=$(( chk ^ 0x3d4233dd )) ;;
          4) chk=$(( chk ^ 0x2a1462b3 )) ;;
        esac
      fi
    done
  done

  witver="${values[0]}"
  if [ "$witver" -eq 0 ]; then
    if [ "$chk" -ne 1 ]; then
      printf 'Invalid address: BIP-173 Bech32 checksum failed for SegWit v0 address.\n' >&2
      return 1
    fi
  elif [ "$witver" -eq 1 ]; then
    # 0x2bc830a3 = 734539939 (BIP-350 Bech32m constant)
    if [ "$chk" -ne 734539939 ]; then
      printf 'Invalid address: BIP-350 Bech32m checksum failed for Taproot v1 address.\n' >&2
      return 1
    fi
  else
    printf 'Invalid address: witness version %s is not supported (only v0 bc1q and v1 bc1p are accepted).\n' "$witver" >&2
    return 1
  fi

  # convertbits(5 -> 8, pad=false) on payload between witness version and 6-char checksum.
  payload_end=$(( data_len - 6 ))
  acc=0
  bits=0
  prog_len=0
  i=1
  while [ "$i" -lt "$payload_end" ]; do
    val="${values[$i]}"
    acc=$(( (acc << 5) | val ))
    bits=$(( bits + 5 ))
    while [ "$bits" -ge 8 ]; do
      bits=$(( bits - 8 ))
      prog_len=$(( prog_len + 1 ))
      if [ "$bits" -gt 0 ]; then
        acc=$(( acc & ((1 << bits) - 1) ))
      else
        acc=0
      fi
    done
    i=$(( i + 1 ))
  done

  if [ "$bits" -ge 5 ]; then
    printf 'Invalid address: non-minimal Bech32/Bech32m padding.\n' >&2
    return 1
  fi
  if [ "$bits" -gt 0 ] && [ "$acc" -ne 0 ]; then
    printf 'Invalid address: non-zero Bech32/Bech32m padding bits.\n' >&2
    return 1
  fi

  if [ "$witver" -eq 0 ] && [ "$prog_len" -eq 20 ]; then
    printf 'p2wpkh\n'
    return 0
  fi
  if [ "$witver" -eq 0 ] && [ "$prog_len" -eq 32 ]; then
    printf 'p2wsh\n'
    return 0
  fi
  if [ "$witver" -eq 1 ] && [ "$prog_len" -eq 32 ]; then
    printf 'p2tr\n'
    return 0
  fi

  printf 'Invalid address: unsupported witness program length (%s bytes for v%s).\n' "$prog_len" "$witver" >&2
  return 1
}

_arc_validate_base58check() {
  local input="$1"
  local len i j ch val carry leading_ones first_nz total_len
  local out=()
  local decoded=()
  local payload_oct="" h1 h2 h1_oct="" expected_hex actual_hex

  len="${#input}"
  if [ "$len" -lt 25 ] || [ "$len" -gt 35 ]; then
    printf 'Invalid address: Base58Check address length must be 25..35 characters.\n' >&2
    return 1
  fi

  leading_ones=0
  while [ "$leading_ones" -lt "$len" ] && [ "${input:$leading_ones:1}" = "1" ]; do
    leading_ones=$(( leading_ones + 1 ))
  done

  i=0
  while [ "$i" -lt 35 ]; do
    out["$i"]=0
    i=$(( i + 1 ))
  done

  i=0
  while [ "$i" -lt "$len" ]; do
    ch="${input:$i:1}"
    val="$(_arc_base58_char_val "$ch")" || {
      printf 'Invalid address: invalid Base58 character.\n' >&2
      return 1
    }
    carry="$val"
    j=34
    while [ "$j" -ge 0 ]; do
      carry=$(( carry + (58 * out[j]) ))
      out["$j"]=$(( carry & 255 ))
      carry=$(( carry >> 8 ))
      j=$(( j - 1 ))
    done
    if [ "$carry" -ne 0 ]; then
      printf 'Invalid address: Base58Check value overflow.\n' >&2
      return 1
    fi
    i=$(( i + 1 ))
  done

  first_nz=0
  while [ "$first_nz" -lt 35 ] && [ "${out[$first_nz]}" -eq 0 ]; do
    first_nz=$(( first_nz + 1 ))
  done

  total_len=$(( leading_ones + 35 - first_nz ))
  if [ "$total_len" -ne 25 ]; then
    printf 'Invalid address: Base58Check payload must decode to exactly 25 bytes.\n' >&2
    return 1
  fi

  i=0
  while [ "$i" -lt "$leading_ones" ]; do
    decoded["$i"]=0
    i=$(( i + 1 ))
  done
  j="$first_nz"
  while [ "$j" -lt 35 ]; do
    decoded["$i"]="${out[$j]}"
    i=$(( i + 1 ))
    j=$(( j + 1 ))
  done

  if [ "${decoded[0]}" -ne 0 ] && [ "${decoded[0]}" -ne 5 ]; then
    printf 'Invalid address: unsupported Base58Check version byte (expected mainnet 1... or 3...).\n' >&2
    return 1
  fi

  i=0
  while [ "$i" -lt 21 ]; do
    payload_oct="${payload_oct}$(printf '\\0%03o' "${decoded[$i]}")"
    i=$(( i + 1 ))
  done

  h1="$(_arc_sha256_octal "$payload_oct")" || return 1
  if [ "${#h1}" -ne 64 ]; then
    printf 'Invalid address: failed to compute SHA-256 digest.\n' >&2
    return 1
  fi

  i=0
  while [ "$i" -lt 64 ]; do
    val=$(( 16#${h1:$i:2} ))
    h1_oct="${h1_oct}$(printf '\\0%03o' "$val")"
    i=$(( i + 2 ))
  done

  h2="$(_arc_sha256_octal "$h1_oct")" || return 1
  if [ "${#h2}" -ne 64 ]; then
    printf 'Invalid address: failed to compute double-SHA-256 digest.\n' >&2
    return 1
  fi

  actual_hex="${h2:0:8}"
  expected_hex="$(printf '%02x%02x%02x%02x' "${decoded[21]}" "${decoded[22]}" "${decoded[23]}" "${decoded[24]}")"

  if [ "$actual_hex" != "$expected_hex" ]; then
    printf 'Invalid address: Base58Check checksum failed.\n' >&2
    return 1
  fi

  if [ "${decoded[0]}" -eq 0 ]; then
    printf 'p2pkh\n'
  else
    printf 'p2sh\n'
  fi
  return 0
}

arc_validate_address() {
  local allow_legacy="false"
  local input=""
  local lower upper
  local re_legacy='^xbt1[0-9a-z]{20,86}$'

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --allow-legacy-xbt-prefix)
        allow_legacy="true"
        ;;
      *)
        if [ -z "$input" ]; then
          input="$1"
        else
          printf 'Usage: arc_validate_address <address> [--allow-legacy-xbt-prefix]\n' >&2
          return 1
        fi
        ;;
    esac
    shift
  done

  if [ -z "$input" ]; then
    printf 'Invalid address: address cannot be empty.\n' >&2
    return 1
  fi

  arc_check_not_secret "$input" || return 1

  case "$input" in
    *[[:space:]]*|*[[:cntrl:]]*)
      printf 'Invalid address: whitespace or control characters are not allowed.\n' >&2
      return 1
      ;;
  esac

  lower="$(LC_ALL=C printf '%s' "$input" | tr '[:upper:]' '[:lower:]')"
  upper="$(LC_ALL=C printf '%s' "$input" | tr '[:lower:]' '[:upper:]')"

  case "$lower" in
    xbt1*)
      if [ "$allow_legacy" != "true" ]; then
        printf 'Invalid address: legacy xbt1... prefix is rejected on mainnet (Knots 29.4.3+ requires bc1q..., bc1p..., 1..., or 3...).\n' >&2
        return 1
      fi
      if [ "$input" != "$lower" ] && [ "$input" != "$upper" ]; then
        printf 'Invalid address: legacy xbt1... mock address cannot mix case.\n' >&2
        return 1
      fi
      if [ "${#lower}" -le 90 ] && [[ "$lower" =~ $re_legacy ]]; then
        printf 'legacy-xbt-mock\n'
        return 0
      fi
      printf 'Invalid address: malformed legacy xbt1... mock address.\n' >&2
      return 1
      ;;
    tb1*|bcrt1*)
      printf 'Invalid address: testnet/regtest addresses are not accepted for mainnet mining.\n' >&2
      return 1
      ;;
    bc1*)
      _arc_validate_bech32 "$input"
      return $?
      ;;
  esac

  case "$input" in
    1*|3*)
      _arc_validate_base58check "$input"
      return $?
      ;;
    m*|n*|2*)
      printf 'Invalid address: testnet/regtest addresses are not accepted for mainnet mining.\n' >&2
      return 1
      ;;
    *)
      printf 'Invalid address: expected a mainnet XBT/Bitcoin address (bc1q..., bc1p..., 1..., or 3...).\n' >&2
      return 1
      ;;
  esac
}

arc_sanitize_worker() {
  local raw="${1:-}"
  local cleaned

  if [ -z "$raw" ]; then
    raw="$(hostname -s 2>/dev/null || hostname 2>/dev/null || printf 'arc-worker')"
  fi

  cleaned="$(LC_ALL=C printf '%s' "$raw" | tr '[:space:]' '-' | tr -cd 'A-Za-z0-9._-')"
  # Strip leading/trailing punctuation so worker never starts with "." or leaves trailing dots.
  cleaned="$(printf '%s' "$cleaned" | sed 's/^[._-]*//; s/[._-]*$//')"
  cleaned="${cleaned:0:48}"
  cleaned="$(printf '%s' "$cleaned" | sed 's/[._-]*$//')"

  if [ -z "$cleaned" ]; then
    cleaned="arc-worker"
  fi

  printf '%s\n' "$cleaned"
  return 0
}
