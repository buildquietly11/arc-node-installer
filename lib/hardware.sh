#!/usr/bin/env bash
# lib/hardware.sh — Cross-platform hardware detection & profile selection.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_HARDWARE_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_HARDWARE_LOADED=1

arc_detect_platform() {
  local uname_s="${ARC_TEST_UNAME_S:-$(uname -s 2>/dev/null || printf 'Unknown')}"
  local uname_m="${ARC_TEST_UNAME_M:-$(uname -m 2>/dev/null || printf 'unknown')}"
  local check_dir="${ARC_CONFIG_DIR:-${HOME:-.}}"
  local mem_kb=""
  local os_pretty=""
  local bat_path=""

  ARC_IS_WSL="false"
  ARC_DISTRO="unknown"
  ARC_CPU_BRAND="unknown"
  ARC_CPU_CORES=1
  ARC_RAM_MB=0
  ARC_DISK_FREE_GB=0
  ARC_HAS_BATTERY="false"

  case "$uname_s" in
    Darwin)
      ARC_OS="macos"
      ;;
    Linux)
      ARC_OS="linux"
      ;;
    *)
      printf 'Unsupported operating system: %s (MVP supports macOS and Linux/WSL2)\n' "$uname_s" >&2
      return 1
      ;;
  esac

  case "$uname_m" in
    arm64|aarch64)
      ARC_ARCH="arm64"
      ;;
    x86_64|amd64)
      ARC_ARCH="x86_64"
      ;;
    *)
      printf 'Unsupported CPU architecture: %s (MVP supports arm64 and x86_64)\n' "$uname_m" >&2
      return 1
      ;;
  esac

  if [ "$ARC_OS" = "macos" ]; then
    if [ -n "${ARC_TEST_DISTRO:-}" ]; then
      ARC_DISTRO="$ARC_TEST_DISTRO"
    elif command -v sw_vers >/dev/null 2>&1; then
      os_pretty="$(sw_vers -productVersion 2>/dev/null || true)"
      ARC_DISTRO="macOS ${os_pretty:-unknown}"
    else
      ARC_DISTRO="macOS"
    fi

    if [ -n "${ARC_TEST_CPU_BRAND:-}" ]; then
      ARC_CPU_BRAND="$ARC_TEST_CPU_BRAND"
    elif command -v sysctl >/dev/null 2>&1; then
      ARC_CPU_BRAND="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || printf 'Apple Silicon / macOS')"
    else
      ARC_CPU_BRAND="macOS ${ARC_ARCH}"
    fi

    if [ -n "${ARC_TEST_CORES:-}" ]; then
      ARC_CPU_CORES="$ARC_TEST_CORES"
    elif command -v sysctl >/dev/null 2>&1; then
      ARC_CPU_CORES="$(sysctl -n hw.ncpu 2>/dev/null || printf '1')"
    fi

    if [ -n "${ARC_TEST_RAM_MB:-}" ]; then
      ARC_RAM_MB="$ARC_TEST_RAM_MB"
    elif command -v sysctl >/dev/null 2>&1; then
      local mem_bytes
      mem_bytes="$(sysctl -n hw.memsize 2>/dev/null || printf '0')"
      if [[ "$mem_bytes" =~ ^[0-9]+$ ]]; then
        ARC_RAM_MB=$(( mem_bytes / 1024 / 1024 ))
      fi
    fi

    if [ -n "${ARC_TEST_HAS_BATTERY:-}" ]; then
      ARC_HAS_BATTERY="$ARC_TEST_HAS_BATTERY"
    elif command -v pmset >/dev/null 2>&1; then
      if pmset -g batt 2>/dev/null | grep -qiE 'InternalBattery|Battery Power'; then
        ARC_HAS_BATTERY="true"
      fi
    fi
  else
    if [ -n "${ARC_TEST_IS_WSL:-}" ]; then
      ARC_IS_WSL="$ARC_TEST_IS_WSL"
    elif [ -r /proc/version ] && grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
      ARC_IS_WSL="true"
    fi

    if [ -n "${ARC_TEST_DISTRO:-}" ]; then
      ARC_DISTRO="$ARC_TEST_DISTRO"
    elif [ -r /etc/os-release ]; then
      os_pretty="$(awk -F= '/^PRETTY_NAME=/{sub(/^PRETTY_NAME=/,""); gsub(/^"|"$/,""); print; exit}' /etc/os-release 2>/dev/null || true)"
      ARC_DISTRO="${os_pretty:-Linux}"
    else
      ARC_DISTRO="Linux"
    fi

    if [ -n "${ARC_TEST_CPU_BRAND:-}" ]; then
      ARC_CPU_BRAND="$ARC_TEST_CPU_BRAND"
    elif [ -r /proc/cpuinfo ]; then
      ARC_CPU_BRAND="$(awk -F: '/^(model name|Model|Hardware)[[:space:]]*:/{sub(/^[[:space:]]+/,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
      ARC_CPU_BRAND="${ARC_CPU_BRAND:-Linux ${ARC_ARCH}}"
    else
      ARC_CPU_BRAND="Linux ${ARC_ARCH}"
    fi

    if [ -n "${ARC_TEST_CORES:-}" ]; then
      ARC_CPU_CORES="$ARC_TEST_CORES"
    elif command -v nproc >/dev/null 2>&1; then
      ARC_CPU_CORES="$(nproc 2>/dev/null || printf '1')"
    elif command -v getconf >/dev/null 2>&1; then
      ARC_CPU_CORES="$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '1')"
    fi

    if [ -n "${ARC_TEST_RAM_MB:-}" ]; then
      ARC_RAM_MB="$ARC_TEST_RAM_MB"
    elif [ -r /proc/meminfo ]; then
      mem_kb="$(awk '/^MemTotal:/{print $2; exit}' /proc/meminfo 2>/dev/null || true)"
      if [[ "$mem_kb" =~ ^[0-9]+$ ]]; then
        ARC_RAM_MB=$(( mem_kb / 1024 ))
      fi
    fi

    if [ -n "${ARC_TEST_HAS_BATTERY:-}" ]; then
      ARC_HAS_BATTERY="$ARC_TEST_HAS_BATTERY"
    elif [ -d /sys/class/power_supply ]; then
      for bat_path in /sys/class/power_supply/BAT*; do
        if [ -e "$bat_path" ]; then
          ARC_HAS_BATTERY="true"
          break
        fi
      done
      if [ "$ARC_HAS_BATTERY" = "false" ]; then
        for bat_path in /sys/class/power_supply/*/type; do
          if [ -r "$bat_path" ] && grep -qi '^Battery$' "$bat_path" 2>/dev/null; then
            ARC_HAS_BATTERY="true"
            break
          fi
        done
      fi
    fi
  fi

  if [ -n "${ARC_TEST_DISK_FREE_GB:-}" ]; then
    ARC_DISK_FREE_GB="$ARC_TEST_DISK_FREE_GB"
  else
    while [ ! -d "$check_dir" ] && [ "$check_dir" != "/" ] && [ -n "$check_dir" ]; do
      check_dir="$(dirname "$check_dir")"
    done
    if [ ! -d "$check_dir" ]; then
      check_dir="${HOME:-/}"
    fi
    if command -v df >/dev/null 2>&1; then
      ARC_DISK_FREE_GB="$(df -Pk "$check_dir" 2>/dev/null | awk 'NR==2 {print int($4 / 1048576)}' || printf '0')"
    fi
  fi

  if ! [[ "$ARC_CPU_CORES" =~ ^[0-9]+$ ]] || [ "$ARC_CPU_CORES" -lt 1 ]; then
    ARC_CPU_CORES=1
  fi
  if ! [[ "$ARC_RAM_MB" =~ ^[0-9]+$ ]]; then
    ARC_RAM_MB=0
  fi
  if ! [[ "$ARC_DISK_FREE_GB" =~ ^[0-9]+$ ]]; then
    ARC_DISK_FREE_GB=0
  fi

  export ARC_OS ARC_ARCH ARC_IS_WSL ARC_DISTRO ARC_CPU_BRAND ARC_CPU_CORES ARC_RAM_MB ARC_DISK_FREE_GB ARC_HAS_BATTERY
  return 0
}

arc_select_profile() {
  local mode="${1:-local}"
  local override_prune_mb="${2:-}"

  if [ -z "${ARC_OS:-}" ] || [ -z "${ARC_ARCH:-}" ]; then
    arc_detect_platform || return 1
  fi

  ARC_BLOCKMAXWEIGHT=785000
  ARC_BLOCKRESERVEDWEIGHT=66000
  ARC_TXINDEX=0

  case "$mode" in
    vps)
      ARC_PROFILE_NAME="Dedicated Cloud Node (VPS)"
      ARC_PRUNE_MB=0
      ARC_DBCACHE_MB=1024
      ARC_PAR=0
      ARC_MAXMEMPOOL_MB=300
      ARC_MAXCONNECTIONS=40
      ;;
    local)
      if [ "$ARC_OS" = "macos" ] && [ "$ARC_ARCH" = "arm64" ]; then
        ARC_PROFILE_NAME="macOS Apple Silicon / Laptop"
        ARC_PRUNE_MB=5500
        ARC_DBCACHE_MB=256
        ARC_PAR=2
        ARC_MAXMEMPOOL_MB=150
        ARC_MAXCONNECTIONS=16
      elif [ "$ARC_OS" = "macos" ]; then
        ARC_PROFILE_NAME="macOS Intel / Laptop"
        ARC_PRUNE_MB=5500
        ARC_DBCACHE_MB=256
        ARC_PAR=2
        ARC_MAXMEMPOOL_MB=150
        ARC_MAXCONNECTIONS=16
      elif [ "$ARC_HAS_BATTERY" = "false" ] && [ "${ARC_RAM_MB:-0}" -ge 16000 ] && [ "${ARC_DISK_FREE_GB:-0}" -ge 25 ]; then
        ARC_PROFILE_NAME="Linux Desktop / Home Server"
        ARC_PRUNE_MB=10000
        ARC_DBCACHE_MB=1024
        ARC_PAR=4
        ARC_MAXMEMPOOL_MB=300
        ARC_MAXCONNECTIONS=24
      else
        ARC_PROFILE_NAME="Linux Laptop / Compact"
        ARC_PRUNE_MB=5500
        ARC_DBCACHE_MB=256
        ARC_PAR=2
        ARC_MAXMEMPOOL_MB=150
        ARC_MAXCONNECTIONS=16
      fi
      ;;
    *)
      printf 'Invalid mode: %s (expected local or vps)\n' "$mode" >&2
      return 1
      ;;
  esac

  if [ -n "$override_prune_mb" ]; then
    if ! [[ "$override_prune_mb" =~ ^[0-9]+$ ]]; then
      printf 'Invalid --prune-mb value: must be 0 (full node) or an integer >= 550\n' >&2
      return 1
    fi
    if [ "$override_prune_mb" -ne 0 ] && [ "$override_prune_mb" -lt 550 ]; then
      printf 'Invalid --prune-mb value (%s): minimum prune size is 550 MB (or 0 for full node)\n' "$override_prune_mb" >&2
      return 1
    fi
    ARC_PRUNE_MB="$override_prune_mb"
  fi

  # Hard consensus/startup invariant: never enable txindex=1 when prune > 0.
  if [ "$mode" = "vps" ] && [ "$ARC_PRUNE_MB" -eq 0 ]; then
    ARC_TXINDEX=1
  else
    ARC_TXINDEX=0
  fi

  export ARC_PROFILE_NAME ARC_PRUNE_MB ARC_DBCACHE_MB ARC_PAR ARC_MAXMEMPOOL_MB ARC_MAXCONNECTIONS ARC_TXINDEX ARC_BLOCKMAXWEIGHT ARC_BLOCKRESERVEDWEIGHT
  return 0
}

arc_detect_lan_ip() {
  local os_name="${ARC_OS:-}"
  local ip=""

  if [ -z "$os_name" ]; then
    if [ "$(uname -s 2>/dev/null || printf '')" = "Darwin" ]; then
      os_name="macos"
    else
      os_name="linux"
    fi
  fi

  if [ "$os_name" = "macos" ]; then
    if command -v ipconfig >/dev/null 2>&1; then
      ip="$(ipconfig getifaddr en0 2>/dev/null || true)"
      if [ -z "$ip" ]; then
        ip="$(ipconfig getifaddr en1 2>/dev/null || true)"
      fi
    fi
    if [ -z "$ip" ] && command -v ifconfig >/dev/null 2>&1; then
      ip="$(ifconfig 2>/dev/null | awk '/inet / && $2 !~ /^127\./ {print $2; exit}' || true)"
    fi
  else
    if command -v ip >/dev/null 2>&1; then
      ip="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)"
    fi
    if [ -z "$ip" ] && command -v hostname >/dev/null 2>&1; then
      ip="$(hostname -I 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && $i !~ /^127\./){print $i; exit}}' || true)"
    fi
  fi

  if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    printf '%s\n' "$ip"
  else
    printf '127.0.0.1\n'
  fi
  return 0
}

arc_check_preflight() {
  local dry_run="${1:-${ARC_DRY_RUN:-false}}"
  local missing=0
  local min_gb=12

  if [ -z "${ARC_OS:-}" ]; then
    arc_detect_platform || return 1
  fi

  if ! command -v curl >/dev/null 2>&1; then
    printf 'Preflight error: required tool "curl" not found in PATH.\n' >&2
    missing=1
  fi
  if ! command -v tar >/dev/null 2>&1; then
    printf 'Preflight error: required tool "tar" not found in PATH.\n' >&2
    missing=1
  fi
  if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1 && ! command -v openssl >/dev/null 2>&1; then
    printf 'Preflight error: required SHA-256 tool ("sha256sum", "shasum", or "openssl") not found in PATH.\n' >&2
    missing=1
  fi
  if ! command -v openssl >/dev/null 2>&1 && ! { [ -r /dev/urandom ] && command -v od >/dev/null 2>&1; }; then
    printf 'Preflight error: CSPRNG source ("openssl" or "/dev/urandom" + "od") not available.\n' >&2
    missing=1
  fi

  if [ "$missing" -ne 0 ]; then
    return 1
  fi

  if [ "${ARC_PRUNE_MB:-5500}" -eq 0 ]; then
    min_gb=25
  elif [ "${ARC_PRUNE_MB:-5500}" -gt 5500 ]; then
    min_gb=16
  fi

  if [ "${ARC_DISK_FREE_GB:-0}" -lt "$min_gb" ]; then
    if [ "$dry_run" = "true" ]; then
      printf 'Preflight warning: %s GB free disk detected; at least %s GB is recommended for this profile.\n' "${ARC_DISK_FREE_GB:-0}" "$min_gb" >&2
      return 0
    fi
    printf 'Preflight error: %s GB free disk detected; at least %s GB is required for this profile.\n' "${ARC_DISK_FREE_GB:-0}" "$min_gb" >&2
    return 1
  fi

  return 0
}
