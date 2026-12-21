#!/bin/sh
# Prints "appid<TAB>name" for installed Steam games (all library folders), sorted by name.
# Looks at the native Steam, the legacy ~/.steam/steam link and the Flatpak install.
for root in "$HOME/.local/share/Steam" "$HOME/.steam/steam" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"; do
  [ -d "$root/steamapps" ] || continue
  echo "$root"
  grep -E '"path"' "$root/steamapps/libraryfolders.vdf" 2>/dev/null | sed -E 's/.*"path"[[:space:]]+"([^"]+)".*/\1/'
done | sort -u | while read -r lib; do
  for f in "$lib"/steamapps/appmanifest_*.acf; do
    [ -f "$f" ] || continue
    id=$(sed -nE 's/.*"appid"[[:space:]]+"([0-9]+)".*/\1/p' "$f" | head -1)
    name=$(sed -nE 's/.*"name"[[:space:]]+"([^"]*)".*/\1/p' "$f" | head -1)
    case "$name" in Proton*|"Steam Linux Runtime"*|"Steamworks Common"*) continue;; esac
    [ -n "$id" ] && [ -n "$name" ] && printf '%s\t%s\n' "$id" "$name"
  done
done | sort -u -t "$(printf '\t')" -k1,1 | sort -t "$(printf '\t')" -k2 -f
