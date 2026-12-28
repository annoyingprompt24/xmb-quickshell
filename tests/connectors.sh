#!/bin/bash
# Script-level tests for the shipped plugins, against a local mock server and fake CLIs.
# These prove our scripts behave; they cannot prove the real services answer the same way.
ROOT=$(cd "$(dirname "$0")/.." && pwd); . "$ROOT/tests/lib.sh"
T=$(mktemp -d); trap 'kill $MOCK_PID 2>/dev/null; rm -rf "$T"' EXIT
export PATH=$ROOT/tests/fakebin:$ROOT/tests/fakecodex:$PATH XMB_CONFIG_DIR=$T/cfg XMB_CORE=$ROOT/xmb XMB_API=1
P=$ROOT/xmb/plugins
start_mock "$T/mock.log"; H=http://127.0.0.1:$MOCK_PORT
echo "plugin manifests"
for d in "$P"/*/; do check "$(basename "$d") validates" python3 -I "$ROOT/xmb/plugin-check.py" "$d"; done
echo "ollama"
out=$(cd "$P/ai-ollama" && XMB_SETTING_HOST=$H XMB_SETTING_MODEL=qwen2:1.5b sh models.sh)
has "$out" '"llama3:8b"' && ok "lists installed models" || bad "lists installed models"
has "$out" 'loaded' && ok "marks loaded models" || bad "marks loaded models"
has "$out" 'default' && ok "marks the default model" || bad "marks the default model"
has "$out" 'bad name' && bad "drops unsafe model names" || ok "drops unsafe model names"
out=$(cd "$P/ai-ollama" && XMB_SETTING_HOST=http://127.0.0.1:1 sh models.sh)
has "$out" 'not reachable' && ok "reports an unreachable server" || bad "reports an unreachable server"
out=$(cd "$P/ai-ollama" && XMB_SETTING_HOST=$H XMB_INPUT='say "hi"' sh ask.sh)
has "$out" 'Mock Ollama (llama3:8b) says: say "hi"' && ok "ask returns the answer (quotes survive)" || bad "ask returns the answer"
echo "openai"
O=$P/ai-openai
out=$(cd "$O" && XMB_SETTING_BASE_URL=$H/v1 XMB_SETTING_MODEL=m XMB_INPUT=hello sh ask.sh)
has "$out" 'Nothing was sent' && ok "first use shows the notice" || bad "first use shows the notice"
[ "$(grep -c 'v1/chat' "$T/mock.log")" = 0 ] && ok "...and sends nothing" || bad "...and sends nothing"
out=$(cd "$O" && XMB_SETTING_BASE_URL=$H/v1 XMB_SETTING_MODEL=m XMB_INPUT=hello sh ask.sh)
has "$out" 'Mock OpenAI (m) says: hello' && ok "second use sends and returns the answer" || bad "second use sends"
grep -q 'v1/chat/completions auth=yes' "$T/mock.log" && ok "the key reached the server" || bad "the key reached the server"
out=$(cd "$O" && XMB_SETTING_BASE_URL=$H/v1 XMB_INPUT=x sh ask.sh)
has "$out" 'Choose a model' && ok "asks for a model first" || bad "asks for a model first"
echo "codex"
out=$(cd "$P/ai-codex" && XMB_SETTING_WORKDIR=/tmp XMB_INPUT='-rf x' sh ask.sh)
has "$out" 'exec  -rf x' && ok "a prompt starting with - cannot read as an option" || bad "leading dash guarded"
echo "containers"
out=$(cd "$P/containers" && sh list.sh)
has "$out" '"web"' && has "$out" 'podman stop web' && ok "running container has a stop action" || bad "running container"
has "$out" 'evil' && bad "unsafe container names are dropped" || ok "unsafe container names are dropped"
echo "claude code"
out=$(cd "$P/ai-claude-code" && python3 -I provider.py)
has "$out" 'refactor-auth' && ok "lists background agents" || bad "lists background agents"
has "$out" 'rm -rf' && bad "unsafe agent ids are dropped" || ok "unsafe agent ids are dropped"
has "$out" 'interactive' && bad "interactive sessions are not listed" || ok "interactive sessions are not listed"
has "$out" '"count": 1' && ok "badge counts agents needing you" || bad "badge"
summary
