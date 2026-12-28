#!/bin/sh
# One question to an OpenAI-compatible chat endpoint. The key is read from the system keyring.
base=${XMB_SETTING_BASE_URL:-https://api.openai.com/v1}
model=${XMB_SETTING_MODEL:-}
keyname=${XMB_SETTING_KEYNAME:-openai}
[ -n "$XMB_INPUT" ] || { echo "Nothing to ask."; exit 1; }
[ -n "$model" ] || { echo "Choose a model first: Settings > Plugins > OpenAI API (your key) > Model name."; exit 1; }

# one-time notice per server: this plugin sends text off the machine
ack="${XMB_CONFIG_DIR:?}/openai.ack.$(printf '%s' "$base" | cksum | cut -d' ' -f1)"
if [ ! -f "$ack" ]; then
    mkdir -p "$XMB_CONFIG_DIR" && : > "$ack"
    printf 'This plugin sends what you type to:\n\n    %s\n\nusing the API key stored in your keyring. Nothing was sent this time.\nAsk again to continue.\n' "$base"
    exit 0
fi

key=$(secret-tool lookup service xmb account "$keyname" 2>/dev/null)
[ -n "$key" ] || { echo "No API key stored. Use \"Set API key…\" first."; exit 1; }

tmp=$(mktemp) || exit 1
trap 'rm -f "$tmp"' EXIT
jq -n --arg m "$model" --arg p "$XMB_INPUT" '{model:$m, messages:[{role:"user", content:$p}]}' > "$tmp"
# the key goes to curl on stdin (-K -), never on a command line
resp=$(printf 'header = "Authorization: Bearer %s"\n' "$key" |
       curl -sS --max-time 120 -K - -H 'Content-Type: application/json' --data-binary "@$tmp" "$base/chat/completions") \
    || { echo "The request failed."; exit 1; }
printf '%s' "$resp" | jq -r '.choices[0].message.content // .error.message // "No answer returned."'
