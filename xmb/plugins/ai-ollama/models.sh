#!/bin/sh
# Ollama models as plugin items: installed models, marking the loaded ones and your default.
host=${XMB_SETTING_HOST:-http://localhost:11434}
if ! tags=$(curl -fsS --max-time 3 "$host/api/tags" 2>/dev/null); then
    jq -n --arg h "$host" '{items:[{label:"Ollama is not reachable", sub:$h, dot:{color:"#ff6a5a"}}]}'
    exit 0
fi
ps=$(curl -fsS --max-time 3 "$host/api/ps" 2>/dev/null) || ps='{"models":[]}'
jq -n --argjson t "$tags" --argjson p "$ps" --arg d "${XMB_SETTING_MODEL:-}" '
  ($p.models // [] | map(.name)) as $loaded |
  {items: [ ($t.models // [])[] | select(.name | test("^[A-Za-z0-9._:/-]+$")) |
    . as $m | ($loaded | index($m.name) != null) as $l | ($m.name == $d) as $def |
    { label: $m.name,
      sub: ((($m.size // 0) / 1e9 * 10 | floor) / 10 | tostring) + " GB",
      cmd: ("sh \"$XMB_CORE/setting.sh\" ai-ollama MODEL \u0027" + $m.name + "\u0027"),
      pill: (([ (if $def then "default" else empty end), (if $l then "loaded" else empty end) ] | join(" · ")) as $txt
             | if $txt == "" then null else {text: $txt, color: (if $l then "#7dffb0" else "#3fd6ea" end)} end),
      dot: (if $l then {color: "#7dffb0"} else null end) }
    | with_entries(select(.value != null)) ]}'
