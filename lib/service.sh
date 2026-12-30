#!/usr/bin/env bash
# lib/service.sh — Cross-platform service supervision (macOS launchd, Linux
# systemd --user, VPS system systemd + UFW) and shell PATH configuration.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_SERVICE_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_SERVICE_LOADED=1

_arc_svc_detect_os() {
  local uname_s="${ARC_TEST_UNAME_S:-}"
  if [ -z "$uname_s" ]; then
    if [ -n "${ARC_OS:-}" ]; then
      printf '%s' "$ARC_OS"
      return 0
    fi
    uname_s="$(uname -s 2>/dev/null || printf 'Unknown')"
  fi
  case "$uname_s" in
    Darwin|macos) printf 'macos' ;;
    Linux|linux) printf 'linux' ;;
    *)
      printf 'Unsupported OS for service supervision: %s\n' "$uname_s" >&2
      return 1
      ;;
  esac
}

_arc_svc_reject_cntrl() {
  local label="${1:-value}"
  local val="${2:-}"
  case "$val" in
    *[[:cntrl:]]*)
      printf 'Service config error: %s contains control characters or newlines.\n' "$label" >&2
      return 1
      ;;
  esac
  return 0
}

# Pure-awk XML escaper (identical under Bash 3.2 / shopt -s compat32).
# Escapes &, <, >, ", and ' for safe inclusion in macOS launchd .plist files.
_arc_xml_escape() {
  printf '%s' "${1:-}" | LC_ALL=C awk '
    BEGIN { ORS = "" }
    {
      if (NR > 1) printf "\n"
      n = length($0)
      out = ""
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (c == "&") out = out "&amp;"
        else if (c == "<") out = out "&lt;"
        else if (c == ">") out = out "&gt;"
        else if (c == "\"") out = out "&quot;"
        else if (c == "\047") out = out "&apos;"
        else out = out c
      }
      printf "%s", out
    }'
}

# Pure-awk systemd ExecStart / path argument escaper (Bash 3.2 / compat32 safe).
# Escapes \, ", and % (%% for systemd specifiers), then wraps in double quotes.
_arc_systemd_escape_arg() {
  local raw="${1:-}"
  local esc
  esc="$(printf '%s' "$raw" | LC_ALL=C awk '
    BEGIN { ORS = "" }
    {
      n = length($0)
      out = ""
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (c == "\\") out = out "\\\\"
        else if (c == "\"") out = out "\\\""
        else if (c == "%") out = out "%%"
        else out = out c
      }
      printf "%s", out
    }')"
  printf '"%s"' "$esc"
}

# Pure-awk systemd scalar value escaper (for WorkingDirectory=, StandardOutput=).
_arc_systemd_escape_value() {
  printf '%s' "${1:-}" | LC_ALL=C awk '
    BEGIN { ORS = "" }
    {
      n = length($0)
      out = ""
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (c == "%") out = out "%%"
        else out = out c
      }
      printf "%s", out
    }'
}

_arc_svc_mktemp_in() {
  local dir="${1:-}"
  [ -n "$dir" ] || return 1
  ( umask 077; mktemp "${dir}/.tmp.XXXXXX" )
}

_arc_svc_resolve_paths() {
  local mode="${1:-local}"
  local config_dir="${2:-}"

  if [ -z "$config_dir" ]; then
    if [ "$mode" = "vps" ]; then
      config_dir="/etc/arcxbt"
    else
      config_dir="${HOME}/.arcxbt"
    fi
  fi

  _arc_svc_reject_cntrl "config_dir" "$config_dir" || return 1

  if [ "$mode" = "vps" ] && [ "$config_dir" = "/etc/arcxbt" ]; then
    _ARC_SVC_BIN_DIR="${ARC_BIN_DIR:-/usr/local/bin}"
    _ARC_SVC_CFG_DIR="/etc/arcxbt"
    _ARC_SVC_KNOTS_DIR="${ARC_KNOTS_DIR:-/var/lib/arcxbt/knots}"
    _ARC_SVC_LOGS_DIR="${ARC_LOGS_DIR:-/var/lib/arcxbt/logs}"
  else
    _ARC_SVC_BIN_DIR="${ARC_BIN_DIR:-${config_dir}/bin}"
    _ARC_SVC_CFG_DIR="${config_dir}/config"
    _ARC_SVC_KNOTS_DIR="${ARC_KNOTS_DIR:-${config_dir}/knots}"
    _ARC_SVC_LOGS_DIR="${ARC_LOGS_DIR:-${config_dir}/logs}"
  fi
  _ARC_SVC_ROOT_DIR="$config_dir"

  _arc_svc_reject_cntrl "bin_dir" "$_ARC_SVC_BIN_DIR" || return 1
  _arc_svc_reject_cntrl "cfg_dir" "$_ARC_SVC_CFG_DIR" || return 1
  _arc_svc_reject_cntrl "knots_dir" "$_ARC_SVC_KNOTS_DIR" || return 1
  _arc_svc_reject_cntrl "logs_dir" "$_ARC_SVC_LOGS_DIR" || return 1
  return 0
}

_arc_write_launchd_plist() {
  local plist_path="$1"
  local label="$2"
  local work_dir="$3"
  local log_path="$4"
  local low_prio="$5"
  shift 5

  local out_dir tmp_path arg
  local esc_label esc_work esc_log esc_arg
  out_dir="$(dirname "$plist_path")"
  ( umask 077; mkdir -p "$out_dir" ) || return 1
  tmp_path="$(_arc_svc_mktemp_in "$out_dir")" || return 1

  esc_label="$(_arc_xml_escape "$label")"
  esc_work="$(_arc_xml_escape "$work_dir")"
  esc_log="$(_arc_xml_escape "$log_path")"

  (
    umask 077
    {
      printf '<?xml version="1.0" encoding="UTF-8"?>\n'
      printf '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
      printf '<plist version="1.0">\n'
      printf '<dict>\n'
      printf '  <key>Label</key>\n'
      printf '  <string>%s</string>\n' "$esc_label"
      printf '  <key>ProgramArguments</key>\n'
      printf '  <array>\n'
      for arg in "$@"; do
        esc_arg="$(_arc_xml_escape "$arg")"
        printf '    <string>%s</string>\n' "$esc_arg"
      done
      printf '  </array>\n'
      printf '  <key>WorkingDirectory</key>\n'
      printf '  <string>%s</string>\n' "$esc_work"
      printf '  <key>RunAtLoad</key>\n'
      printf '  <true/>\n'
      printf '  <key>KeepAlive</key>\n'
      printf '  <true/>\n'
      if [ "$low_prio" = "true" ]; then
        printf '  <key>ProcessType</key>\n'
        printf '  <string>Background</string>\n'
        printf '  <key>LowPriorityIO</key>\n'
        printf '  <true/>\n'
      fi
      printf '  <key>StandardOutPath</key>\n'
      printf '  <string>%s</string>\n' "$esc_log"
      printf '  <key>StandardErrorPath</key>\n'
      printf '  <string>%s</string>\n' "$esc_log"
      printf '</dict>\n'
      printf '</plist>\n'
    } > "$tmp_path"
  ) || {
    rm -f "$tmp_path"
    return 1
  }

  chmod 0600 "$tmp_path"
  mv -f "$tmp_path" "$plist_path"
  return 0
}

_arc_write_systemd_unit() {
  local unit_path="$1"
  local description="$2"
  local after_units="$3"
  local wants_units="$4"
  local work_dir="$5"
  local log_path="$6"
  local is_system="$7"
  local exec_start="$8"

  local out_dir tmp_path esc_work esc_log unit_mode
  out_dir="$(dirname "$unit_path")"
  if [ "$is_system" = "true" ]; then
    mkdir -p "$out_dir" || return 1
    unit_mode="0644"
  else
    ( umask 077; mkdir -p "$out_dir" ) || return 1
    unit_mode="0600"
  fi

  tmp_path="$(_arc_svc_mktemp_in "$out_dir")" || return 1
  esc_work="$(_arc_systemd_escape_value "$work_dir")"
  esc_log="$(_arc_systemd_escape_value "$log_path")"

  (
    umask 077
    {
      printf '[Unit]\n'
      printf 'Description=%s\n' "$description"
      printf 'After=%s\n' "$after_units"
      if [ -n "$wants_units" ]; then
        printf 'Wants=%s\n' "$wants_units"
      fi
      printf '\n[Service]\n'
      printf 'Type=simple\n'
      if [ "$is_system" = "true" ]; then
        printf 'User=arcnode\n'
        printf 'Group=arcnode\n'
        printf 'LimitNOFILE=65535\n'
        printf 'PrivateTmp=true\n'
      fi
      printf 'WorkingDirectory=%s\n' "$esc_work"
      printf 'ExecStart=%s\n' "$exec_start"
      printf 'Restart=always\n'
      printf 'RestartSec=5\n'
      printf 'NoNewPrivileges=true\n'
      printf 'StandardOutput=append:%s\n' "$esc_log"
      printf 'StandardError=append:%s\n' "$esc_log"
      printf '\n[Install]\n'
      if [ "$is_system" = "true" ]; then
        printf 'WantedBy=multi-user.target\n'
      else
        printf 'WantedBy=default.target\n'
      fi
    } > "$tmp_path"
  ) || {
    rm -f "$tmp_path"
    return 1
  }

  chmod "$unit_mode" "$tmp_path"
  mv -f "$tmp_path" "$unit_path"
  return 0
}

arc_configure_vps_firewall() {
  if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ]; then
    return 0
  fi
  if [ "$(id -u)" -ne 0 ]; then
    printf 'VPS firewall error: root privileges are required to configure UFW.\n' >&2
    return 1
  fi
  if ! command -v ufw >/dev/null 2>&1; then
    printf 'Warning: ufw is not installed; manually ensure TCP 22 & 23334 are allowed and TCP 8332, 7152, 8000 are denied.\n' >&2
    return 0
  fi

  ufw allow 22/tcp >/dev/null || return 1
  ufw allow 23334/tcp >/dev/null || return 1
  ufw deny 8332/tcp >/dev/null || return 1
  ufw deny 7152/tcp >/dev/null || return 1
  ufw deny 8000/tcp >/dev/null || return 1
  if ufw status 2>/dev/null | grep -qi 'Status: inactive'; then
    ufw --force enable >/dev/null || return 1
  fi
  return 0
}

_arc_ensure_vps_user() {
  if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ]; then
    return 0
  fi
  if [ "$(id -u)" -ne 0 ]; then
    printf 'VPS service error: root privileges are required for --mode vps.\n' >&2
    return 1
  fi
  if ! id -u arcnode >/dev/null 2>&1; then
    if command -v useradd >/dev/null 2>&1; then
      useradd --system --home-dir /var/lib/arcxbt --shell /usr/sbin/nologin --user-group arcnode || return 1
    else
      printf 'VPS service error: useradd not found; create system user "arcnode" manually.\n' >&2
      return 1
    fi
  fi
  if [ -d "$_ARC_SVC_CFG_DIR" ]; then
    chown -R arcnode:arcnode "$_ARC_SVC_CFG_DIR" || return 1
  fi
  if [ -d "$_ARC_SVC_KNOTS_DIR" ]; then
    chown -R arcnode:arcnode "$_ARC_SVC_KNOTS_DIR" || return 1
  fi
  if [ -d "$_ARC_SVC_LOGS_DIR" ]; then
    chown -R arcnode:arcnode "$_ARC_SVC_LOGS_DIR" || return 1
  fi
  return 0
}

_arc_launchd_rebootstrap() {
  local uid="$1"
  local label="$2"
  local plist_path="$3"
  local wait_s=0

  launchctl bootout "gui/${uid}/${label}" >/dev/null 2>&1 || true
  while [ "$wait_s" -lt 10 ] && launchctl print "gui/${uid}/${label}" >/dev/null 2>&1; do
    sleep 1
    wait_s=$(( wait_s + 1 ))
  done
  launchctl bootstrap "gui/${uid}" "$plist_path"
}

arc_install_services() {
  local mode="${1:-local}"
  local config_dir="${2:-}"
  local enable_tunnel="${3:-false}"
  local os_name

  case "$mode" in
    local|vps) ;;
    *)
      printf 'Invalid service mode: %s (expected local or vps)\n' "$mode" >&2
      return 1
      ;;
  esac

  os_name="$(_arc_svc_detect_os)" || return 1
  _arc_svc_resolve_paths "$mode" "$config_dir" || return 1

  ( umask 077; mkdir -p "$_ARC_SVC_LOGS_DIR" ) || return 1

  if [ "$mode" = "vps" ]; then
    if [ "$os_name" != "linux" ]; then
      printf 'VPS mode requires Linux systemd.\n' >&2
      return 1
    fi

    local sys_dir="${ARC_SYSTEMD_SYSTEM_DIR:-/etc/systemd/system}"
    _arc_svc_reject_cntrl "systemd_system_dir" "$sys_dir" || return 1

    _arc_ensure_vps_user || return 1

    local exec_knots exec_gw exec_tun
    exec_knots="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/bitcoind") $(_arc_systemd_escape_arg "-conf=${_ARC_SVC_KNOTS_DIR}/bitcoin.conf") $(_arc_systemd_escape_arg "-datadir=${_ARC_SVC_KNOTS_DIR}")"
    exec_gw="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/ratum-gateway") -c $(_arc_systemd_escape_arg "${_ARC_SVC_CFG_DIR}/datum_gateway_config.json")"

    _arc_write_systemd_unit \
      "${sys_dir}/arc-knots.service" \
      "ArcXBT Bitcoin Knots (Blake2b-256) Node" \
      "network-online.target" \
      "network-online.target" \
      "$_ARC_SVC_KNOTS_DIR" \
      "${_ARC_SVC_LOGS_DIR}/knots.log" \
      "true" \
      "$exec_knots" || return 1

    _arc_write_systemd_unit \
      "${sys_dir}/arc-ratum-gateway.service" \
      "ArcXBT DATUM ratum-gateway" \
      "network-online.target arc-knots.service" \
      "arc-knots.service" \
      "$_ARC_SVC_ROOT_DIR" \
      "${_ARC_SVC_LOGS_DIR}/ratum-gateway.console.log" \
      "true" \
      "$exec_gw" || return 1

    if [ "$enable_tunnel" = "true" ]; then
      exec_tun="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/arc-tunnel") -c $(_arc_systemd_escape_arg "${_ARC_SVC_CFG_DIR}/tunnel.conf")"
      _arc_write_systemd_unit \
        "${sys_dir}/arc-tunnel.service" \
        "ArcXBT Outbound L4 TCP Stratum Bridge" \
        "network-online.target arc-ratum-gateway.service" \
        "arc-ratum-gateway.service" \
        "$_ARC_SVC_ROOT_DIR" \
        "${_ARC_SVC_LOGS_DIR}/tunnel.log" \
        "true" \
        "$exec_tun" || return 1
    fi

    arc_configure_vps_firewall || return 1

    if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v systemctl >/dev/null 2>&1; then
      systemctl daemon-reload || return 1
      systemctl enable --now arc-knots.service arc-ratum-gateway.service || return 1
      if [ "$enable_tunnel" = "true" ]; then
        systemctl enable --now arc-tunnel.service || return 1
      fi
    fi
    return 0
  fi

  # --mode local
  if [ "$os_name" = "macos" ]; then
    local la_dir="${ARC_LAUNCHAGENTS_DIR:-${HOME}/Library/LaunchAgents}"
    _arc_svc_reject_cntrl "launchagents_dir" "$la_dir" || return 1

    local knots_low_prio="true"
    if [ "${ARC_KNOTS_FAST_SYNC:-false}" = "true" ] || [ "${ARC_KNOTS_FAST_SYNC:-0}" = "1" ]; then
      knots_low_prio="false"
    fi

    _arc_write_launchd_plist \
      "${la_dir}/com.arcxbt.knots.plist" \
      "com.arcxbt.knots" \
      "$_ARC_SVC_KNOTS_DIR" \
      "${_ARC_SVC_LOGS_DIR}/knots.log" \
      "$knots_low_prio" \
      "${_ARC_SVC_BIN_DIR}/bitcoind" \
      "-conf=${_ARC_SVC_KNOTS_DIR}/bitcoin.conf" \
      "-datadir=${_ARC_SVC_KNOTS_DIR}" || return 1

    _arc_write_launchd_plist \
      "${la_dir}/com.arcxbt.ratum-gateway.plist" \
      "com.arcxbt.ratum-gateway" \
      "$_ARC_SVC_ROOT_DIR" \
      "${_ARC_SVC_LOGS_DIR}/ratum-gateway.console.log" \
      "false" \
      "${_ARC_SVC_BIN_DIR}/ratum-gateway" \
      "-c" \
      "${_ARC_SVC_CFG_DIR}/datum_gateway_config.json" || return 1

    if [ "$enable_tunnel" = "true" ]; then
      _arc_write_launchd_plist \
        "${la_dir}/com.arcxbt.tunnel.plist" \
        "com.arcxbt.tunnel" \
        "$_ARC_SVC_ROOT_DIR" \
        "${_ARC_SVC_LOGS_DIR}/tunnel.log" \
        "false" \
        "${_ARC_SVC_BIN_DIR}/arc-tunnel" \
        "-c" \
        "${_ARC_SVC_CFG_DIR}/tunnel.conf" || return 1
    fi

    if [ "${ARC_TELEMETRY_DISABLED:-false}" != "true" ] && [ "${ARC_TELEMETRY_DISABLED:-0}" != "1" ]; then
      _arc_write_launchd_plist \
        "${la_dir}/com.arcxbt.watch.plist" \
        "com.arcxbt.watch" \
        "$_ARC_SVC_ROOT_DIR" \
        "${_ARC_SVC_LOGS_DIR}/watch.log" \
        "true" \
        "${_ARC_SVC_BIN_DIR}/arc-node" \
        "--config-dir" \
        "$_ARC_SVC_ROOT_DIR" \
        "watch" \
        "--interval" \
        "15" || return 1
    fi

    if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v launchctl >/dev/null 2>&1; then
      local uid cookie_wait
      uid="$(id -u)"
      _arc_launchd_rebootstrap "$uid" "com.arcxbt.knots" "${la_dir}/com.arcxbt.knots.plist" || return 1

      # Wait briefly for bitcoind to create .cookie before starting ratum-gateway.
      cookie_wait=0
      while [ "$cookie_wait" -lt 5 ] && [ ! -r "${_ARC_SVC_KNOTS_DIR}/.cookie" ]; do
        sleep 1
        cookie_wait=$(( cookie_wait + 1 ))
      done

      _arc_launchd_rebootstrap "$uid" "com.arcxbt.ratum-gateway" "${la_dir}/com.arcxbt.ratum-gateway.plist" || return 1

      if [ "$enable_tunnel" = "true" ]; then
        _arc_launchd_rebootstrap "$uid" "com.arcxbt.tunnel" "${la_dir}/com.arcxbt.tunnel.plist" || return 1
      fi

      if [ -f "${la_dir}/com.arcxbt.watch.plist" ]; then
        _arc_launchd_rebootstrap "$uid" "com.arcxbt.watch" "${la_dir}/com.arcxbt.watch.plist" || true
      fi
    fi
    return 0
  fi

  # Linux local mode: ~/.config/systemd/user/
  local user_dir="${ARC_SYSTEMD_USER_DIR:-${HOME}/.config/systemd/user}"
  _arc_svc_reject_cntrl "systemd_user_dir" "$user_dir" || return 1

  local exec_knots exec_gw exec_tun exec_watch
  exec_knots="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/bitcoind") $(_arc_systemd_escape_arg "-conf=${_ARC_SVC_KNOTS_DIR}/bitcoin.conf") $(_arc_systemd_escape_arg "-datadir=${_ARC_SVC_KNOTS_DIR}")"
  exec_gw="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/ratum-gateway") -c $(_arc_systemd_escape_arg "${_ARC_SVC_CFG_DIR}/datum_gateway_config.json")"

  _arc_write_systemd_unit \
    "${user_dir}/arc-knots.service" \
    "ArcXBT Bitcoin Knots (Blake2b) Node" \
    "network-online.target" \
    "network-online.target" \
    "$_ARC_SVC_KNOTS_DIR" \
    "${_ARC_SVC_LOGS_DIR}/knots.log" \
    "false" \
    "$exec_knots" || return 1

  _arc_write_systemd_unit \
    "${user_dir}/arc-ratum-gateway.service" \
    "ArcXBT DATUM ratum-gateway" \
    "network-online.target arc-knots.service" \
    "arc-knots.service" \
    "$_ARC_SVC_ROOT_DIR" \
    "${_ARC_SVC_LOGS_DIR}/ratum-gateway.console.log" \
    "false" \
    "$exec_gw" || return 1

  if [ "$enable_tunnel" = "true" ]; then
    exec_tun="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/arc-tunnel") -c $(_arc_systemd_escape_arg "${_ARC_SVC_CFG_DIR}/tunnel.conf")"
    _arc_write_systemd_unit \
      "${user_dir}/arc-tunnel.service" \
      "ArcXBT Outbound L4 TCP Stratum Bridge" \
      "network-online.target arc-ratum-gateway.service" \
      "arc-ratum-gateway.service" \
      "$_ARC_SVC_ROOT_DIR" \
      "${_ARC_SVC_LOGS_DIR}/tunnel.log" \
      "false" \
      "$exec_tun" || return 1
  fi

  if [ "${ARC_TELEMETRY_DISABLED:-false}" != "true" ] && [ "${ARC_TELEMETRY_DISABLED:-0}" != "1" ]; then
    exec_watch="$(_arc_systemd_escape_arg "${_ARC_SVC_BIN_DIR}/arc-node") --config-dir $(_arc_systemd_escape_arg "$_ARC_SVC_ROOT_DIR") watch --interval 15"
    _arc_write_systemd_unit \
      "${user_dir}/arc-watch.service" \
      "ArcXBT Background Telemetry Watcher" \
      "network-online.target arc-ratum-gateway.service" \
      "arc-ratum-gateway.service" \
      "$_ARC_SVC_ROOT_DIR" \
      "${_ARC_SVC_LOGS_DIR}/watch.log" \
      "false" \
      "$exec_watch" || return 1
  fi

  if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v systemctl >/dev/null 2>&1; then
    if systemctl --user daemon-reload >/dev/null 2>&1; then
      systemctl --user enable --now arc-knots.service arc-ratum-gateway.service || return 1
      if [ "$enable_tunnel" = "true" ]; then
        systemctl --user enable --now arc-tunnel.service || return 1
      fi
      if [ -f "${user_dir}/arc-watch.service" ]; then
        systemctl --user enable --now arc-watch.service || true
      fi
    else
      printf 'Notice: systemd --user bus is unavailable in this session; unit files were written to %s.\n' "$user_dir" >&2
      printf 'Run "loginctl enable-linger %s" or launch manually if on WSL2/headless shell.\n' "${USER:-$(id -un)}" >&2
    fi
  fi
  return 0
}

_arc_append_path_block() {
  local rc_file="$1"
  local bin_dir="$2"
  local marker="# Added by arc-node-installer"
  local target_file rc_dir tmp_path path_line orig_mode dir link_t

  _arc_svc_reject_cntrl "rc_file" "$rc_file" || return 1
  _arc_svc_reject_cntrl "bin_dir" "$bin_dir" || return 1

  # Follow symlinks without GNU readlink -f so dotfiles managers (stow/chezmoi) stay intact.
  target_file="$rc_file"
  local hops=0
  while [ -L "$target_file" ] && [ "$hops" -lt 16 ]; do
    dir="$(CDPATH='' cd -- "$(dirname -- "$target_file")" && pwd -P)"
    link_t="$(readlink "$target_file" 2>/dev/null || true)"
    [ -n "$link_t" ] || break
    case "$link_t" in
      /*) target_file="$link_t" ;;
      *) target_file="${dir}/${link_t}" ;;
    esac
    hops=$(( hops + 1 ))
  done
  _arc_svc_reject_cntrl "rc_target" "$target_file" || return 1

  if [ -f "$target_file" ] && grep -Fq "$marker" "$target_file" 2>/dev/null; then
    return 0
  fi

  orig_mode="0644"
  if [ -f "$target_file" ]; then
    orig_mode="$(stat -c '%a' "$target_file" 2>/dev/null || stat -f '%Lp' "$target_file" 2>/dev/null || printf '0644')"
    case "$orig_mode" in
      [0-7][0-7][0-7]|[0-7][0-7][0-7][0-7]) ;;
      *) orig_mode="0644" ;;
    esac
  fi

  rc_dir="$(dirname "$target_file")"
  mkdir -p "$rc_dir" || return 1
  tmp_path="$(_arc_svc_mktemp_in "$rc_dir")" || return 1

  if [ "$bin_dir" = "${ARC_SHELL_HOME:-$HOME}/.arcxbt/bin" ]; then
    path_line='export PATH="$HOME/.arcxbt/bin:$HOME/.local/bin:$PATH"'
  else
    local esc_bin
    esc_bin="$(printf '%s' "$bin_dir" | sed "s/'/'\\\\''/g")"
    path_line="export PATH='${esc_bin}':\"\$HOME/.local/bin:\$PATH\""
  fi

  (
    if [ -f "$target_file" ]; then
      cat "$target_file" > "$tmp_path" || exit 1
    fi
    {
      printf '\n%s\n' "$marker"
      printf '%s\n' "$path_line"
    } >> "$tmp_path"
  ) || {
    rm -f "$tmp_path"
    return 1
  }

  chmod "$orig_mode" "$tmp_path"
  mv -f "$tmp_path" "$target_file"
  return 0
}

arc_configure_shell_path() {
  local shell_home="${ARC_SHELL_HOME:-$HOME}"
  local bin_dir="${1:-${shell_home}/.arcxbt/bin}"
  local os_name

  os_name="$(_arc_svc_detect_os)" || return 1

  if [ "$os_name" = "macos" ]; then
    _arc_append_path_block "${shell_home}/.zshrc" "$bin_dir" || return 1
    _arc_append_path_block "${shell_home}/.zprofile" "$bin_dir" || return 1
  else
    _arc_append_path_block "${shell_home}/.bashrc" "$bin_dir" || return 1
  fi
  return 0
}

_arc_svc_targets() {
  local target="${1:-all}"
  case "$target" in
    knots) printf 'knots\n' ;;
    gateway) printf 'gateway\n' ;;
    tunnel) printf 'tunnel\n' ;;
    watch) printf 'watch\n' ;;
    all) printf 'knots\ngateway\ntunnel\nwatch\n' ;;
    *)
      printf 'Invalid service target: %s (expected knots, gateway, tunnel, watch, or all)\n' "$target" >&2
      return 1
      ;;
  esac
}

_arc_svc_label_for() {
  case "$1" in
    knots) printf 'com.arcxbt.knots' ;;
    gateway) printf 'com.arcxbt.ratum-gateway' ;;
    tunnel) printf 'com.arcxbt.tunnel' ;;
    watch) printf 'com.arcxbt.watch' ;;
    *) return 1 ;;
  esac
}

_arc_svc_unit_for() {
  case "$1" in
    knots) printf 'arc-knots.service' ;;
    gateway) printf 'arc-ratum-gateway.service' ;;
    tunnel) printf 'arc-tunnel.service' ;;
    watch) printf 'arc-watch.service' ;;
    *) return 1 ;;
  esac
}

arc_service_action() {
  local action="${1:-}"
  local target="${2:-all}"
  local mode="${3:-${ARC_MODE:-local}}"
  local os_name svc label unit uid plist_path unit_path

  case "$action" in
    start|stop|restart|status|remove) ;;
    *)
      printf 'Usage: arc_service_action <start|stop|restart|status|remove> [knots|gateway|tunnel|watch|all] [local|vps]\n' >&2
      return 1
      ;;
  esac

  os_name="$(_arc_svc_detect_os)" || return 1
  local targets_list
  targets_list="$(_arc_svc_targets "$target")" || return 1

  if [ "$mode" = "vps" ]; then
    local sys_dir="${ARC_SYSTEMD_SYSTEM_DIR:-/etc/systemd/system}"
    while IFS= read -r svc; do
      [ -n "$svc" ] || continue
      unit="$(_arc_svc_unit_for "$svc")"
      unit_path="${sys_dir}/${unit}"
      if { [ "$svc" = "tunnel" ] || [ "$svc" = "watch" ]; } && [ ! -f "$unit_path" ] && [ "$target" = "all" ]; then
        continue
      fi
      case "$action" in
        start)
          [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ] || systemctl start "$unit"
          ;;
        stop)
          [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ] || systemctl stop "$unit" 2>/dev/null || true
          ;;
        restart)
          [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ] || systemctl restart "$unit"
          ;;
        status)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ]; then
            printf '%s: unit=%s\n' "$svc" "$unit_path"
          elif command -v systemctl >/dev/null 2>&1; then
            printf '%s: %s\n' "$svc" "$(systemctl is-active "$unit" 2>/dev/null || printf 'inactive')"
          else
            printf '%s: unknown (systemctl not found)\n' "$svc"
          fi
          ;;
        remove)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v systemctl >/dev/null 2>&1; then
            systemctl disable --now "$unit" >/dev/null 2>&1 || true
          fi
          rm -f "$unit_path"
          ;;
      esac
    done <<EOF_VPS_TARGETS
$targets_list
EOF_VPS_TARGETS
    if [ "$action" = "remove" ] && [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v systemctl >/dev/null 2>&1; then
      systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    return 0
  fi

  # --mode local
  if [ "$os_name" = "macos" ]; then
    local la_dir="${ARC_LAUNCHAGENTS_DIR:-${HOME}/Library/LaunchAgents}"
    uid="$(id -u)"
    while IFS= read -r svc; do
      [ -n "$svc" ] || continue
      label="$(_arc_svc_label_for "$svc")"
      plist_path="${la_dir}/${label}.plist"
      if { [ "$svc" = "tunnel" ] || [ "$svc" = "watch" ]; } && [ ! -f "$plist_path" ] && [ "$target" = "all" ]; then
        continue
      fi
      case "$action" in
        start)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v launchctl >/dev/null 2>&1; then
            launchctl bootstrap "gui/${uid}" "$plist_path" 2>/dev/null || launchctl kickstart -k "gui/${uid}/${label}"
          fi
          ;;
        stop)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v launchctl >/dev/null 2>&1; then
            launchctl bootout "gui/${uid}/${label}" >/dev/null 2>&1 || true
          fi
          ;;
        restart)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v launchctl >/dev/null 2>&1; then
            launchctl kickstart -k "gui/${uid}/${label}" 2>/dev/null || \
              _arc_launchd_rebootstrap "$uid" "$label" "$plist_path"
          fi
          ;;
        status)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ]; then
            printf '%s: plist=%s\n' "$svc" "$plist_path"
          elif command -v launchctl >/dev/null 2>&1; then
            if launchctl print "gui/${uid}/${label}" >/dev/null 2>&1; then
              printf '%s: active\n' "$svc"
            else
              printf '%s: inactive\n' "$svc"
            fi
          else
            printf '%s: unknown (launchctl not found)\n' "$svc"
          fi
          ;;
        remove)
          if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v launchctl >/dev/null 2>&1; then
            launchctl bootout "gui/${uid}/${label}" >/dev/null 2>&1 || true
          fi
          rm -f "$plist_path"
          ;;
      esac
    done <<EOF_MAC_TARGETS
$targets_list
EOF_MAC_TARGETS
    return 0
  fi

  # Linux local mode: systemd --user
  local user_dir="${ARC_SYSTEMD_USER_DIR:-${HOME}/.config/systemd/user}"
  while IFS= read -r svc; do
    [ -n "$svc" ] || continue
    unit="$(_arc_svc_unit_for "$svc")"
    unit_path="${user_dir}/${unit}"
    if { [ "$svc" = "tunnel" ] || [ "$svc" = "watch" ]; } && [ ! -f "$unit_path" ] && [ "$target" = "all" ]; then
      continue
    fi
    case "$action" in
      start)
        [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ] || systemctl --user start "$unit"
        ;;
      stop)
        [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ] || systemctl --user stop "$unit" 2>/dev/null || true
        ;;
      restart)
        [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ] || systemctl --user restart "$unit"
        ;;
      status)
        if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" = "1" ]; then
          printf '%s: unit=%s\n' "$svc" "$unit_path"
        elif command -v systemctl >/dev/null 2>&1; then
          printf '%s: %s\n' "$svc" "$(systemctl --user is-active "$unit" 2>/dev/null || printf 'inactive')"
        else
          printf '%s: unknown (systemctl not found)\n' "$svc"
        fi
        ;;
      remove)
        if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v systemctl >/dev/null 2>&1; then
          systemctl --user disable --now "$unit" >/dev/null 2>&1 || true
        fi
        rm -f "$unit_path"
        ;;
    esac
  done <<EOF_LIN_TARGETS
$targets_list
EOF_LIN_TARGETS
  if [ "$action" = "remove" ] && [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload >/dev/null 2>&1 || true
  fi
  return 0
}
