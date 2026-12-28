#!/bin/sh
# setting.sh <plugin> <KEY> <value|->   Saves one plugin setting to $XMB_CONFIG_DIR/settings/<plugin>.env.
# A value of "-" means "use $XMB_INPUT" (what the user typed in the menu).
set -e
p=$1; k=$2; v=$3
[ "$v" = "-" ] && v=$XMB_INPUT
case $p in ''|*[!a-z0-9-]*) echo "bad plugin name" >&2; exit 1 ;; esac
case $k in ''|*[!A-Za-z0-9_]*) echo "bad setting name" >&2; exit 1 ;; esac
v=$(printf '%s' "$v" | tr -d '\n\r')
d=${XMB_CONFIG_DIR:?}/settings
mkdir -p "$d"
f=$d/$p.env
{ [ -f "$f" ] && grep -v "^$k=" "$f"; printf '%s=%s\n' "$k" "$v"; } > "$f.tmp" || true
mv "$f.tmp" "$f"
