#!/bin/sh
# Prints every plugin manifest, its saved settings and the enable/disable lists, in @@-delimited blocks that
# shell.qml parses. Needs XMB_CORE (the menu's folder) and XMB_CONFIG_DIR (~/.config/xmb).
core=${XMB_CORE:?XMB_CORE not set}
cfg=${XMB_CONFIG_DIR:?XMB_CONFIG_DIR not set}

for list in enabled disabled; do
  printf '@@LIST\t%s\n' "$list"
  [ -f "$cfg/plugins.$list" ] && head -c 65536 "$cfg/plugins.$list"
  echo
done

emit() {   # origin, folder
  for d in "$2"/*/; do
    [ -f "${d}plugin.json" ] || continue
    d=${d%/}
    printf '@@PLUGIN\t%s\t%s\n' "$1" "$d"
    head -c 65536 "$d/plugin.json"; echo
    printf '@@SETTINGS\t%s\n' "${d##*/}"
    [ -f "$cfg/settings/${d##*/}.env" ] && head -c 65536 "$cfg/settings/${d##*/}.env"
    echo
  done
}
emit shipped "$core/plugins"
emit user "$cfg/plugins"
