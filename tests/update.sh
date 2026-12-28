#!/bin/bash
# Tests for update.sh against a local static server and a fake qs. No network, no real menu.
ROOT=$(cd "$(dirname "$0")/.." && pwd); . "$ROOT/tests/lib.sh"
T=$(mktemp -d); SRV=""
trap 'kill $SRV 2>/dev/null; pkill -f "sleep 30" 2>/dev/null; rm -rf "$T"' EXIT
export PATH=$ROOT/tests/fakeqs:$PATH XDG_CACHE_HOME=$T/cache FAKE_QS=$T/qs HOME=$T/home
mkdir -p "$T/srv/dl" "$T/qs" "$T/home"
python3 -I "$ROOT/tests/static_server.py" "$T/srv" "$T/port" & SRV=$!
for _ in $(seq 1 15); do [ -s "$T/port" ] && break; sleep 0.2; done; PORT=$(cat "$T/port")
export XMB_UPDATE_URL=http://127.0.0.1:$PORT/latest XMB_UPDATE_DL=http://127.0.0.1:$PORT/dl

# release <version> [broken|badsum|traversal|symlink|wrongver]
release() {
    v=$1; mode=${2:-}; w=$T/build; rm -rf "$w"; mkdir -p "$w/xmb-quickshell/xmb"
    echo "// menu $v" > "$w/xmb-quickshell/xmb/shell.qml"; echo "$v" > "$w/xmb-quickshell/VERSION"
    echo 'echo hi' > "$w/xmb-quickshell/xmb/detect.sh"
    [ "$mode" = broken ] && echo "// BROKEN" >> "$w/xmb-quickshell/xmb/shell.qml"
    [ "$mode" = wrongver ] && echo 9.9.9 > "$w/xmb-quickshell/VERSION"
    [ "$mode" = symlink ] && ln -s /etc/passwd "$w/xmb-quickshell/xmb/link"
    d=$T/srv/dl/v$v; mkdir -p "$d"
    if [ "$mode" = traversal ]; then tar -czf "$d/xmb-quickshell-$v.tar.gz" -C "$w" --transform 's#^xmb-quickshell/xmb/detect.sh#../evil#' xmb-quickshell
    else tar -czf "$d/xmb-quickshell-$v.tar.gz" -C "$w" xmb-quickshell; fi
    (cd "$d" && sha256sum "xmb-quickshell-$v.tar.gz" > SHA256SUMS)
    [ "$mode" = badsum ] && echo "0000000000000000000000000000000000000000000000000000000000000000  xmb-quickshell-$v.tar.gz" > "$d/SHA256SUMS"
    printf '{"tag_name":"v%s","name":"v%s","assets":[]}' "$v" "$v" > "$T/srv/latest"
}
fresh_core() {   # fresh_core <version>: a core at that version, with the menu "running"
    export XMB_CORE=$T/home/cfg/quickshell/xmb; rm -rf "$T/home/cfg" "$T/cache" "$T/qs"/*; mkdir -p "$XMB_CORE" "$T/qs"
    echo "// menu $1" > "$XMB_CORE/shell.qml"; echo "$1" > "$XMB_CORE/VERSION"; : > "$T/qs/running"
}
U="sh $ROOT/xmb/update.sh"

echo "check"
fresh_core 0.3.0; release 0.3.1
out=$($U check --force); has "$out" "Update available: 0.3.1" && ok "finds a newer release" || bad "finds a newer release ($out)"
out=$($U provider); has "$out" '"Update to 0.3.1"' && has "$out" '"badge"' && ok "provider offers the update with a badge" || bad "provider offers the update"
python3 -I -c "import json,sys; json.loads(sys.argv[1])" "$out" && ok "provider output is valid JSON" || bad "provider JSON"
release 0.3.0; out=$($U check --force); has "$out" "up to date" && ok "same version: nothing to do" || bad "same version"
release 0.2.0; out=$($U check --force); has "$out" "up to date" && ok "an older release is never offered" || bad "older release offered"
out=$(XMB_UPDATE_URL=http://127.0.0.1:1/x $U check --force); has "$out" "Could not reach GitHub" && ok "offline: says so, does not crash" || bad "offline ($out)"
out=$(XMB_SETTING_CHECK=false XMB_UPDATE_URL=http://127.0.0.1:1/x $U provider); has "$out" '"Updates"' && ok "provider still works with checks off" || bad "checks off"

echo "applying"
fresh_core 0.3.0; release 0.3.1
$U apply >"$T/out" 2>&1
[ "$(cat "$XMB_CORE/VERSION")" = 0.3.1 ] && ok "new version installed" || bad "new version installed ($(cat "$T/out"))"
[ "$(cat "$XMB_CORE.prev/VERSION")" = 0.3.0 ] && ok "previous version kept for rollback" || bad "previous kept"
[ -x "$XMB_CORE/detect.sh" ] && ok "scripts are executable" || bad "scripts executable"
[ -f "$T/qs/running" ] && ok "the menu was restarted and is up" || bad "restarted"
[ ! -e "$XMB_CORE.new" ] && [ ! -e "$T/cache/lock" ] && ok "no staging folder or lock left behind" || bad "leftovers"
out=$($U apply); has "$out" "Already up to date" && ok "applying again is a no-op" || bad "second apply"

echo "rollback"
$U rollback >/dev/null 2>&1
[ "$(cat "$XMB_CORE/VERSION")" = 0.3.0 ] && [ "$(cat "$XMB_CORE.prev/VERSION")" = 0.3.1 ] && ok "rollback swaps back" || bad "rollback swaps back"
$U rollback >/dev/null 2>&1
[ "$(cat "$XMB_CORE/VERSION")" = 0.3.1 ] && ok "rollback twice goes forward again" || bad "rollback twice"
fresh_core 0.3.0; out=$($U rollback 2>&1); has "$out" "no previous version" && ok "rollback with nothing to go back to says so" || bad "rollback none"

echo "refusals (the installed version must be untouched)"
for mode in badsum traversal symlink wrongver; do
    fresh_core 0.3.0; release 0.3.1 $mode; $U apply >"$T/out" 2>&1
    [ "$(cat "$XMB_CORE/VERSION")" = 0.3.0 ] && [ ! -e "$XMB_CORE.prev" ] && [ ! -e "$T/home/cfg/quickshell/evil" ] && [ ! -e "$T/evil" ] && ok "$mode release is refused" || bad "$mode release is refused"
done
fresh_core 0.3.0; release 0.3.1; head -c 100 "$T/srv/dl/v0.3.1/xmb-quickshell-0.3.1.tar.gz" > "$T/trunc"; cp "$T/trunc" "$T/srv/dl/v0.3.1/xmb-quickshell-0.3.1.tar.gz"
$U apply >/dev/null 2>&1; [ "$(cat "$XMB_CORE/VERSION")" = 0.3.0 ] && ok "a truncated download is refused" || bad "truncated"
fresh_core 0.3.0; ln -s "$XMB_CORE" "$T/home/devlink"; release 0.3.1; (XMB_CORE=$T/home/devlink $U apply >/dev/null 2>&1); [ "$(cat "$XMB_CORE/VERSION")" = 0.3.0 ] && ok "a symlinked (development) core is never replaced" || bad "symlink core"

echo "a release that won't start"
fresh_core 0.3.0; release 0.3.1 broken; $U apply >"$T/out" 2>&1
[ "$(cat "$XMB_CORE/VERSION")" = 0.3.0 ] && ok "rolled back automatically" || bad "auto rollback ($(cat "$T/out"))"
[ -f "$T/qs/running" ] && ok "the old version is running again" || bad "old version running"
has "$(cat "$T/out")" "did not start" && ok "the user is told why" || bad "told why"
out=$($U provider); has "$out" "Update to" && bad "a failed version isn't offered again" || ok "a failed version isn't offered again"
echo "a closed menu"
fresh_core 0.3.0; rm "$T/qs/running"; release 0.3.1; $U apply >"$T/out" 2>&1
[ "$(cat "$XMB_CORE/VERSION")" = 0.3.1 ] && [ ! -f "$T/qs/starts" ] && ok "if the menu wasn't running it is updated but not started" || bad "closed menu"
summary
