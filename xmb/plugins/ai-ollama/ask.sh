#!/bin/sh
# One question to a local Ollama model; the answer is printed for the menu's panel.
host=${XMB_SETTING_HOST:-http://localhost:11434}
model=${XMB_SETTING_MODEL:-}
[ -n "$XMB_INPUT" ] || { echo "Nothing to ask."; exit 1; }
if [ -z "$model" ]; then
    model=$(curl -fsS --max-time 5 "$host/api/tags" 2>/dev/null | jq -r '.models[0].name // empty')
fi
[ -n "$model" ] || { echo "No model chosen and none installed at $host."; echo "Install one with: ollama pull <model>"; exit 1; }
body=$(jq -n --arg m "$model" --arg p "$XMB_INPUT" '{model:$m, messages:[{role:"user", content:$p}], stream:false}')
resp=$(curl -fsS --max-time 300 -H 'Content-Type: application/json' -d "$body" "$host/api/chat") || { echo "Could not get an answer from Ollama at $host."; exit 1; }
printf '%s' "$resp" | jq -r '.message.content // .error // "No answer returned."'
