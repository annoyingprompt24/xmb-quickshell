#!/bin/bash
# Loads the real menu in a hidden Quickshell instance (no window is shown) and drives it over IPC:
# plugin discovery, providers, the input box and answer panel, the Settings > Plugins manager.
ROOT=$(cd "$(dirname "$0")/.." && pwd); . "$ROOT/tests/lib.sh"
T=$(mktemp -d); QP=""
cleanup() { [ -n "$QP" ] && { kill "$QP" 2>/dev/null; sleep 0.3; kill -9 "$QP" 2>/dev/null; }; kill $MOCK_PID 2>/dev/null; rm -rf "$T" /tmp/xmb-test-pwned; }
trap cleanup EXIT

mkdir -p "$T/quickshell" "$T/xmb/settings" "$T/xmb/plugins/my-test" "$T/xmb/plugins/broken" "$T/xmb/plugins/future"
cp -r "$ROOT/xmb" "$T/quickshell/xmb"; cp "$ROOT/VERSION" "$T/quickshell/xmb/VERSION"
export XDG_CACHE_HOME=$T/cache XMB_UPDATE_URL=http://127.0.0.1:1/none   # never touch the network
start_mock "$T/mock.log"
echo "HOST=http://127.0.0.1:$MOCK_PORT" > "$T/xmb/settings/ai-ollama.env"
cat > "$T/xmb/plugins/my-test/plugin.json" <<'J'
{ "api": 1, "name": "my-test", "category": {"name": "Mine", "glyph": "X", "position": "before:Power"},
  "items": [ {"label": "Tricky <b>text</b> & $(touch /tmp/xmb-test-pwned)", "cmd": "echo plain", "output": "panel"} ] }
J
echo '{ nope' > "$T/xmb/plugins/broken/plugin.json"
echo '{"api": 99, "name": "future", "category": {"name": "F"}}' > "$T/xmb/plugins/future/plugin.json"

export XDG_CONFIG_HOME=$T PATH=$ROOT/tests/fakebin:$PATH
unset XMB_HOST_EXEC
qs -c xmb >"$T/qs.log" 2>&1 & QP=$!
ipc() { qs -c xmb ipc call xmb "$@" 2>&1; }
idx() { python3 -I -c "import json,sys; l=json.loads(sys.argv[1]); print(next((i for i,x in enumerate(l) if x.startswith(sys.argv[2])), -1))" "$1" "$2"; }
for _ in $(seq 1 30); do [ "$(ipc isOpen)" = false ] && break; sleep 0.3; done
sleep 3

echo "discovery and placement"
[ "$(ipc isOpen)" = false ] && ok "menu loads hidden" || bad "menu loads hidden"
AI=$(ipc categoryIndex AI); GAMES=$(ipc categoryIndex Games); MINE=$(ipc categoryIndex Mine); POWER=$(ipc categoryIndex Power)
[ "$AI" = $((GAMES + 1)) ] && ok "AI category sits after Games (position)" || bad "AI after Games ($AI vs $GAMES)"
[ "$MINE" = $((POWER - 1)) ] && ok "a user plugin's category sits before Power" || bad "Mine before Power"
[ "$(ipc categoryIndex Containers)" = -1 ] && ok "a shipped plugin that isn't default-on stays hidden" || bad "containers hidden by default"

echo "providers"
ipc refresh >/dev/null; sleep 3; ipc focusCategory "$AI" >/dev/null; L=$(ipc itemLabels)
has "$L" 'refactor-auth' && ok "Claude Code agents appear" || bad "Claude Code agents appear"
has "$L" 'llama3:8b' && ok "Ollama models appear" || bad "Ollama models appear"
has "$L" 'Ask Codex' && bad "a connector whose CLI is missing is hidden" || ok "a connector whose CLI is missing is hidden"
has "$L" 'Ask OpenAI' && bad "OpenAI is off until enabled" || ok "OpenAI is off until enabled"

echo "input box and answer panel"
n=$(idx "$L" "Ask Ollama"); ipc select "$n" >/dev/null; ipc activateSel >/dev/null
[ "$(ipc inputActive)" = true ] && ok "an item with input opens the text box" || bad "text box opens"
ipc submit 'ping <b>bold</b>' >/dev/null; sleep 2.5
P=$(ipc panelText)
has "$P" 'Mock Ollama (llama3:8b) says: ping <b>bold</b>' && ok "the answer appears in the panel as plain text" || bad "panel shows the answer ($P)"
[ "$(ipc inputActive)" = false ] && ok "the text box closes after submit" || bad "text box closes"

echo "untrusted text"
ipc focusCategory "$MINE" >/dev/null; ipc select 0 >/dev/null; ipc activateSel >/dev/null; sleep 1.5
has "$(ipc panelText)" plain && ok "a label with markup and \$() is just text" || bad "tricky label"
[ ! -e /tmp/xmb-test-pwned ] && ok "nothing in a label was executed" || bad "INJECTION"

echo "bad plugins"
sed 's/\x1b\[[0-9;]*m//g' "$T/qs.log" | grep -q 'xmb plugin broken: manifest is not valid JSON' && ok "invalid manifest skipped with a reason" || bad "invalid manifest logged"
sed 's/\x1b\[[0-9;]*m//g' "$T/qs.log" | grep -q 'xmb plugin future: needs plugin API 99' && ok "unsupported api skipped with a reason" || bad "api mismatch logged"
[ "$(sed 's/\x1b\[[0-9;]*m//g' "$T/qs.log" | grep -c 'xmb plugin broken')" = 1 ] && ok "each problem is logged once, not on every rescan" || bad "log noise"

echo "Settings > Updates"
ipc focusCategory "$(ipc categoryIndex Settings)" >/dev/null; has "$(ipc itemLabels)" Updates && ok "the Updates entry is in Settings" || bad "Updates entry in Settings"

echo "Settings > Plugins"
S=$(ipc categoryIndex Settings); ipc focusCategory "$S" >/dev/null; L=$(ipc itemLabels)
n=$(idx "$L" Plugins); ipc select "$n" >/dev/null; ipc activateSel >/dev/null; L=$(ipc itemLabels)
has "$L" 'OpenAI API' && ok "every plugin is listed" || bad "plugins listed"
n=$(idx "$L" "OpenAI"); ipc select "$n" >/dev/null; ipc activateSel >/dev/null
ipc select 0 >/dev/null; ipc activateSel >/dev/null; sleep 2.5
grep -qx ai-openai "$T/xmb/plugins.enabled" 2>/dev/null && ok "Enable writes plugins.enabled" || bad "Enable writes plugins.enabled"
ipc refresh >/dev/null; sleep 2.5; ipc focusCategory "$AI" >/dev/null
has "$(ipc itemLabels)" 'Ask OpenAI' && ok "the plugin appears once enabled" || bad "plugin appears once enabled"
echo "log hygiene"
n=$(sed 's/\x1b\[[0-9;]*m//g' "$T/qs.log" | grep -cE "Unable to assign|TypeError|ReferenceError"); [ "$n" = 0 ] && ok "no QML binding or type errors in the log" || bad "QML errors in the log ($n)"
summary
