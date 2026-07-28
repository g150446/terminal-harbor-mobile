#!/usr/bin/env bash
# Enable / check / disable Android Wi-Fi debugging over ADB.
# Usage:
#   ./scripts/adb-wifi.sh          # same as: on
#   ./scripts/adb-wifi.sh on [serial]
#   ./scripts/adb-wifi.sh status
#   ./scripts/adb-wifi.sh off
set -euo pipefail

PORT="${ADB_WIFI_PORT:-5555}"
CONNECT_TIMEOUT="${ADB_CONNECT_TIMEOUT:-8}"

die() {
  echo "error: $*" >&2
  exit 1
}

find_adb() {
  if command -v adb >/dev/null 2>&1; then
    command -v adb
    return
  fi
  local candidates=(
    "${ANDROID_HOME:-}/platform-tools/adb"
    "${ANDROID_SDK_ROOT:-}/platform-tools/adb"
    "$HOME/Library/Android/sdk/platform-tools/adb"
    "/opt/homebrew/bin/adb"
    "/usr/local/bin/adb"
  )
  local c
  for c in "${candidates[@]}"; do
    if [[ -n "$c" && -x "$c" ]]; then
      echo "$c"
      return
    fi
  done
  die "adb not found. Install Android platform-tools or set ANDROID_HOME."
}

ADB="$(find_adb)"

adb_cmd() {
  if [[ -n "${SERIAL:-}" ]]; then
    "$ADB" -s "$SERIAL" "$@"
  else
    "$ADB" "$@"
  fi
}

list_devices() {
  "$ADB" devices -l | awk 'NR>1 && $1!="" {print}'
}

usb_serials() {
  local lines
  lines="$(list_devices || true)"
  if [[ -z "$lines" ]]; then
    return 0
  fi
  local usb
  usb="$(echo "$lines" | awk '$2=="device" && $0 ~ /usb:/ {print $1}')"
  if [[ -n "$usb" ]]; then
    echo "$usb"
    return
  fi
  echo "$lines" | awk '$2=="device" && $1 !~ /emulator-/ {print $1}'
}

pick_serial() {
  if [[ -n "${1:-}" ]]; then
    SERIAL="$1"
    return
  fi
  if [[ -n "${ANDROID_SERIAL:-}" ]]; then
    SERIAL="$ANDROID_SERIAL"
    return
  fi
  local serials count
  serials="$(usb_serials | awk 'NF' | sort -u)"
  count="$(echo "$serials" | awk 'NF' | wc -l | tr -d ' ')"
  if [[ "$count" -eq 0 ]]; then
    die "no adb device in 'device' state. Plug in USB, enable USB debugging, and authorize this computer."
  fi
  if [[ "$count" -gt 1 ]]; then
    echo "multiple devices:" >&2
    echo "$serials" | sed 's/^/  /' >&2
    die "pass a serial: $0 on <serial>  (or set ANDROID_SERIAL)"
  fi
  SERIAL="$(echo "$serials" | awk 'NF{print; exit}')"
}

host_ipv4s() {
  # Portable-ish: ifconfig on macOS, ip on Linux.
  if command -v ip >/dev/null 2>&1; then
    ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1
  else
    ifconfig 2>/dev/null | awk '/inet / && $2 != "127.0.0.1" {print $2}'
  fi
}

ip_to_int() {
  local IFS=.
  # shellcheck disable=SC2086
  set -- $1
  echo $(( ($1 << 24) + ($2 << 16) + ($3 << 8) + $4 ))
}

same_slash24() {
  local a b
  a="$(ip_to_int "$1")"
  b="$(ip_to_int "$2")"
  # Compare first 24 bits
  [[ $((a >> 8)) -eq $((b >> 8)) ]]
}

# Print candidate device IPv4s as: score\tip\tiface
# Higher score is better.
device_ip_candidates() {
  local raw
  raw="$(adb_cmd shell "ip -o -f inet addr show 2>/dev/null" 2>/dev/null || true)"
  if [[ -z "$raw" ]]; then
    return 1
  fi

  local host_ips
  host_ips="$(host_ipv4s | awk 'NF' || true)"

  while IFS= read -r line; do
    # format: "16: ccmni2    inet 100.64.40.106/8 ..."
    local iface ip
    iface="$(echo "$line" | awk '{print $2}' | tr -d ':')"
    ip="$(echo "$line" | awk '{for(i=1;i<=NF;i++) if($i=="inet"){print $(i+1); exit}}' | cut -d/ -f1)"
    [[ -z "$ip" || "$ip" == "127.0.0.1" ]] && continue

    local score=10
    case "$iface" in
      wlan*|wifi*|wl*) score=100 ;;
      ap*|rndis*|usb*|eth*) score=80 ;;
      ccmni*|rmnet*|pdp*|wwan*|venet*) score=1 ;; # cellular / modem
      lo*) continue ;;
      *) score=20 ;;
    esac

    # Boost if shares /24 with any host address (typical LAN / tether)
    local hip
    while IFS= read -r hip; do
      [[ -z "$hip" ]] && continue
      if same_slash24 "$ip" "$hip"; then
        score=$((score + 50))
        break
      fi
    done <<< "$host_ips"

    # Prefer private ranges over CGNAT/public
    case "$ip" in
      10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) score=$((score + 15)) ;;
      100.*) score=$((score - 20)) ;; # often CGNAT / carrier
    esac

    printf '%s\t%s\t%s\n' "$score" "$ip" "$iface"
  done <<< "$raw"
}

device_ip() {
  local best
  best="$(device_ip_candidates 2>/dev/null | sort -nr | head -1 || true)"
  if [[ -z "$best" ]]; then
    return 1
  fi
  local score ip iface
  score="$(echo "$best" | awk -F'\t' '{print $1}')"
  ip="$(echo "$best" | awk -F'\t' '{print $2}')"
  iface="$(echo "$best" | awk -F'\t' '{print $3}')"
  if [[ "$score" -lt 30 ]]; then
    echo "warning: best candidate $ip ($iface) looks weak (cellular?). Prefer same Wi-Fi as Mac." >&2
  fi
  echo "$ip"
  # stash for status messages
  SELECTED_IFACE="$iface"
  SELECTED_SCORE="$score"
}

adb_connect_with_timeout() {
  local target="$1"
  # adb connect can hang on unreachable IPs; bound it.
  if command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$CONNECT_TIMEOUT" "$ADB" connect "$target"
  elif command -v timeout >/dev/null 2>&1; then
    timeout "$CONNECT_TIMEOUT" "$ADB" connect "$target"
  else
    # macOS often lacks timeout(1); use background + wait
    local out_file
    out_file="$(mktemp)"
    "$ADB" connect "$target" >"$out_file" 2>&1 &
    local pid=$!
    local i=0
    while kill -0 "$pid" 2>/dev/null; do
      if [[ "$i" -ge "$CONNECT_TIMEOUT" ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        rm -f "$out_file"
        echo "failed to connect to $target (timeout ${CONNECT_TIMEOUT}s)"
        return 1
      fi
      sleep 1
      i=$((i + 1))
    done
    wait "$pid" || true
    cat "$out_file"
    rm -f "$out_file"
  fi
}

cmd_status() {
  echo "adb: $ADB"
  echo "devices:"
  "$ADB" devices -l
  echo "host ipv4:"
  host_ipv4s | sed 's/^/  /' || true
  if SERIAL="$(usb_serials | awk 'NF{print; exit}')" && [[ -n "$SERIAL" ]]; then
    echo "candidates on $SERIAL (score ip iface):"
    device_ip_candidates 2>/dev/null | sort -nr | sed 's/^/  /' || echo "  (none)"
    if ip="$(device_ip 2>/dev/null)"; then
      echo "selected: $ip (${SELECTED_IFACE:-?})"
    fi
  fi
}

cmd_on() {
  pick_serial "${1:-}"
  echo "using device: $SERIAL"
  local state
  state="$(adb_cmd get-state 2>/dev/null || true)"
  if [[ "$state" != "device" ]]; then
    die "device $SERIAL is not ready (state=${state:-unknown}). Unlock phone and allow USB debugging."
  fi

  local ip
  # Avoid subshell so SELECTED_IFACE/SELECTED_SCORE stay set.
  if ! ip="$(device_ip 2>/dev/null)"; then
    die "could not determine device LAN IP. Connect the phone to the same Wi-Fi as this Mac."
  fi
  # Re-run candidate pick in this shell for labels (cheap).
  local best score iface
  best="$(device_ip_candidates 2>/dev/null | sort -nr | head -1 || true)"
  score="$(echo "$best" | awk -F'\t' '{print $1}')"
  iface="$(echo "$best" | awk -F'\t' '{print $3}')"
  echo "device ip: $ip (${iface:-iface?}, score=${score:-?})"

  echo "switching to tcpip mode on port $PORT ..."
  adb_cmd tcpip "$PORT" >/dev/null
  sleep 1

  # After tcpip, USB serial may briefly drop; reconnect via IP.
  local target="$ip:$PORT"
  echo "connecting $target ..."
  local out
  out="$(adb_connect_with_timeout "$target" 2>&1 || true)"
  echo "$out"
  if ! echo "$out" | grep -qiE 'connected to|already connected'; then
    echo "candidates were:" >&2
    device_ip_candidates 2>/dev/null | sort -nr | sed 's/^/  /' >&2 || true
    die "adb connect failed. Same Wi-Fi as Mac? Retry USB then: $0 on"
  fi

  echo
  echo "devices:"
  "$ADB" devices -l
  echo
  echo "Wi-Fi debugging ready. You can unplug USB."
  echo "Flutter: flutter run -d ${target}"
}

cmd_off() {
  local lines targets
  lines="$(list_devices || true)"
  targets="$(echo "$lines" | awk -v p=":$PORT" '$2=="device" && index($1,p){print $1}')"
  if [[ -z "$targets" ]]; then
    targets="$(echo "$lines" | awk '$2=="device" && $1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+$/ {print $1}')"
  fi
  if [[ -z "$targets" ]]; then
    echo "no Wi-Fi adb targets to disconnect"
  else
    while IFS= read -r t; do
      [[ -z "$t" ]] && continue
      echo "disconnect $t"
      "$ADB" disconnect "$t" >/dev/null || true
    done <<< "$targets"
  fi
  if SERIAL="$(usb_serials | awk 'NF{print; exit}')" && [[ -n "$SERIAL" ]]; then
    echo "restoring USB mode on $SERIAL"
    "$ADB" -s "$SERIAL" usb >/dev/null 2>&1 || true
  fi
  echo "devices:"
  "$ADB" devices -l
}

usage() {
  cat <<EOF
Usage: $(basename "$0") [on|status|off] [serial]

  on [serial]   Enable Wi-Fi debugging (default). Phone must be on USB once.
  status        Show adb devices and ranked device IPs
  off           Disconnect Wi-Fi adb sessions

Env:
  ANDROID_SERIAL        default device serial
  ANDROID_HOME          SDK root (for finding adb)
  ADB_WIFI_PORT         TCP port (default 5555)
  ADB_CONNECT_TIMEOUT   seconds (default 8)
EOF
}

main() {
  local cmd="${1:-on}"
  shift || true
  case "$cmd" in
    on|enable|wifi) cmd_on "${1:-}" ;;
    status|st|ls) cmd_status ;;
    off|disable|disconnect) cmd_off ;;
    -h|--help|help) usage ;;
    *)
      usage >&2
      die "unknown command: $cmd"
      ;;
  esac
}

main "$@"
