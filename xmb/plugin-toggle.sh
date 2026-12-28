#!/bin/sh
# plugin-toggle.sh <plugin> on|off   Edits $XMB_CONFIG_DIR/plugins.enabled and plugins.disabled (one name per line).
set -e
p=$1; mode=$2
case $p in ''|*[!a-z0-9-]*) echo "bad plugin name" >&2; exit 1 ;; esac
cfg=${XMB_CONFIG_DIR:?}
mkdir -p "$cfg"
drop() { [ -f "$cfg/plugins.$1" ] && { grep -vx "$p" "$cfg/plugins.$1" > "$cfg/plugins.$1.tmp" || true; mv "$cfg/plugins.$1.tmp" "$cfg/plugins.$1"; }; return 0; }
case $mode in
  on)  drop disabled; grep -qx "$p" "$cfg/plugins.enabled" 2>/dev/null || echo "$p" >> "$cfg/plugins.enabled" ;;
  off) drop enabled;  grep -qx "$p" "$cfg/plugins.disabled" 2>/dev/null || echo "$p" >> "$cfg/plugins.disabled" ;;
  *) echo "usage: plugin-toggle.sh <plugin> on|off" >&2; exit 1 ;;
esac
