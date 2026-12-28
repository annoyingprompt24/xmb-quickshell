# shared helpers for the test scripts
pass=0; fail=0
ok()   { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
bad()  { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
# check "description" <command...>   passes when the command succeeds
check() { d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
has()  { printf '%s' "$1" | grep -qF -- "$2"; }          # has "$text" "needle"
summary() { echo; echo "$pass passed, $fail failed"; [ "$fail" = 0 ]; }
start_mock() {   # sets MOCK_PID and MOCK_PORT; log goes to $1
    rm -f "$T/port"; python3 -I "$ROOT/tests/mock_server.py" "$T/port" "$1" & MOCK_PID=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do [ -s "$T/port" ] && break; sleep 0.2; done
    MOCK_PORT=$(cat "$T/port")
}
