#!/bin/sh
# Containers as plugin items. Names are checked before they go into a command.
rt=${XMB_SETTING_RUNTIME:-podman}
case $rt in podman|docker) ;; *) rt=podman ;; esac
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
if ! command -v "$rt" >/dev/null 2>&1; then
    printf '{"items":[{"label":"%s is not installed","dot":{"color":"#ff6a5a"}}]}\n' "$(esc "$rt")"
    exit 0
fi
printf '{"items":['
first=1
$rt ps -a --format '{{.Names}}	{{.Status}}	{{.Image}}' 2>/dev/null | while IFS='	' read -r name status image; do
    case $name in ''|*[!A-Za-z0-9_.-]*) continue ;; esac
    [ "$first" = 1 ] && first=0 || printf ','
    case $status in
        Up*) pill='{"text":"running","color":"#7dffb0"}'; dot='{"color":"#7dffb0"}'
             cmd="\$XMB_TERMINAL $rt logs -f $name"; close=",\"close\":{\"cmd\":\"$rt stop $name\"}" ;;
        *)   pill='{"text":"stopped","color":"#99d8f4"}'; dot='{"color":"#99d8f4"}'
             cmd="$rt start $name"; close="" ;;
    esac
    printf '{"label":"%s","sub":"%s","pill":%s,"dot":%s,"cmd":"%s"%s}' "$name" "$(esc "$image")" "$pill" "$dot" "$(esc "$cmd")" "$close"
done
printf ']}\n'
