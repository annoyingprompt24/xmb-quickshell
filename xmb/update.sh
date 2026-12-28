#!/bin/sh
# Update checker and updater for the menu itself (the "core"; your plugins and settings live elsewhere and are never touched).
#
#   update.sh check [--force]   look for a newer release (at most every 6 hours unless --force)
#   update.sh apply             download, verify, swap in, restart, and roll back by itself if the menu won't start
#   update.sh rollback          swap back to the previous version (run it again to swap forward)
#   update.sh status            what is installed, what is known to be available
#   update.sh provider          JSON for the Settings > Updates entry (plugin "updates")
#
# The previous version is kept next to the core as <core>.prev.
# Releases come from GitHub. The download is checked against the release's SHA256SUMS: that catches a corrupt or
# truncated download, but it does not prove who published it (both files come from the same place).
# Test overrides: XMB_CORE, XMB_UPDATE_URL (the "latest release" JSON), XMB_UPDATE_DL (asset base URL), XMB_NO_RESTART.
set -u

cfg=${XDG_CONFIG_HOME:-$HOME/.config}
core=${XMB_CORE:-$cfg/quickshell/xmb}
core=${core%/}
parent=$(dirname "$core"); base=$(basename "$core")
cache=${XDG_CACHE_HOME:-$HOME/.cache}/xmb-update
repo=${XMB_UPDATE_REPO:-annoyingprompt24/xmb-quickshell}
api=${XMB_UPDATE_URL:-}
dl=${XMB_UPDATE_DL:-}
VER_RE='^[0-9]+(\.[0-9]+)*$'
TAG_RE='^v[0-9]+(\.[0-9]+)*$'
INTERVAL=21600      # seconds between automatic checks
RETRY=3600          # after a failed check

have() { command -v "$1" >/dev/null 2>&1; }
say()  { printf '%s\n' "$1"; }
note() { say "$1"; have notify-send && notify-send "XMB menu" "$1" 2>/dev/null; return 0; }
die()  { note "$1"; exit 1; }
gh_ok() { have gh && gh auth status >/dev/null 2>&1; }

current() {
    v=$(head -n1 "$core/VERSION" 2>/dev/null | tr -d '[:space:]')
    printf '%s' "$v" | grep -Eq "$VER_RE" && printf '%s' "$v" || printf '0.0.0'
}
prev_version() {
    v=$(head -n1 "$core.prev/VERSION" 2>/dev/null | tr -d '[:space:]')
    printf '%s' "$v" | grep -Eq "$VER_RE" && printf '%s' "$v"
}
# newer A B: A is a higher version than B
newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)" = "$1" ]; }

# --- talking to GitHub -------------------------------------------------------------------------------------------
latest_tag() {
    json=$(curl -fsSL --max-time 6 -A xmb-update -H 'Accept: application/vnd.github+json' \
           "${api:-https://api.github.com/repos/$repo/releases/latest}" 2>/dev/null) || json=""
    # a private repository answers 404 without a login: use the GitHub CLI's if there is one
    if [ -z "$json" ] && [ -z "$api" ] && gh_ok; then json=$(gh api "repos/$repo/releases/latest" 2>/dev/null) || json=""; fi
    tag=$(printf '%s' "$json" | tr -d '\n' | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    printf '%s' "$tag" | grep -Eq "$TAG_RE" || return 1
    printf '%s' "$tag"
}
fetch_asset() {   # <tag> <file> <destination>
    url=${dl:-https://github.com/$repo/releases/download}/$1/$2
    curl -fsSL --max-time 180 --max-filesize 52428800 -A xmb-update -o "$3" "$url" 2>/dev/null && return 0
    [ -z "$dl" ] && gh_ok && gh release download "$1" -R "$repo" -p "$2" -O "$3" --clobber >/dev/null 2>&1
}

# --- the cache of the last check ---------------------------------------------------------------------------------
cached() { sed -n "s/^$1=//p" "$cache/state" 2>/dev/null | head -n1; }
refresh() {   # refresh [force]
    mkdir -p "$cache"
    now=$(date +%s); at=$(cached checked); ok=$(cached ok)
    age=$((now - ${at:-0})); limit=$INTERVAL; [ "$ok" = 1 ] || limit=$RETRY
    [ "${1:-}" = force ] || [ "$age" -ge "$limit" ] || return 0
    if tag=$(latest_tag); then ok=1; else ok=0; tag=$(cached tag); fi
    printf 'checked=%s\nok=%s\ntag=%s\n' "$now" "$ok" "$tag" > "$cache/state.tmp" && mv "$cache/state.tmp" "$cache/state"
}
available() {   # prints the newer version (without v) when there is one the user hasn't had fail
    tag=$(cached tag); [ -n "$tag" ] || return 1
    [ "$tag" != "$(cat "$cache/skip" 2>/dev/null)" ] || return 1
    newer "${tag#v}" "$(current)" && printf '%s' "${tag#v}"
}

# --- the menu process --------------------------------------------------------------------------------------------
running() { have qs && qs -c "$base" ipc call xmb isOpen >/dev/null 2>&1; }
wait_for() {   # wait_for up|down seconds
    n=0
    while [ "$n" -lt "$2" ]; do
        if running; then [ "$1" = up ] && return 0; else [ "$1" = down ] && return 0; fi
        sleep 1; n=$((n + 1))
    done
    return 1
}
restart_menu() {
    [ -z "${XMB_NO_RESTART:-}" ] || return 0
    qs kill -c "$base" >/dev/null 2>&1
    wait_for down 6 || return 1
    mkdir -p "$cache"
    setsid qs -c "$base" >"$cache/qs.log" 2>&1 < /dev/null &
    wait_for up 25
}

# --- swapping versions -------------------------------------------------------------------------------------------
swap_with_prev() {
    [ -d "$core.prev" ] || return 1
    rm -rf "$core.swap"
    mv "$core" "$core.swap" && mv "$core.prev" "$core" && mv "$core.swap" "$core.prev"
}

cmd_apply() {
    [ -L "$core" ] && die "$core is a symlink (a development copy?), so it won't be replaced. Update it yourself."
    [ -f "$core/shell.qml" ] || die "No menu found at $core."
    mkdir -p "$cache"
    mkdir "$cache/lock" 2>/dev/null || die "Another update is already running."
    work=$(mktemp -d "$cache/work.XXXXXX") || { rmdir "$cache/lock"; die "Could not make a work folder."; }
    trap 'rm -rf "$work" "$cache/lock" "$core.new"' EXIT

    tag=$(latest_tag) || die "Could not reach GitHub to look for updates."
    ver=${tag#v}; cur=$(current)
    newer "$ver" "$cur" || { say "Already up to date (version $cur)."; exit 0; }
    say "Updating $cur -> $ver"

    tarball=xmb-quickshell-$ver.tar.gz
    fetch_asset "$tag" "$tarball" "$work/$tarball"   || die "Download failed ($tarball)."
    fetch_asset "$tag" SHA256SUMS "$work/SHA256SUMS" || die "Download failed (SHA256SUMS). Nothing was changed."
    [ "$(grep -c " $tarball\$" "$work/SHA256SUMS")" = 1 ] || die "SHA256SUMS has no entry for $tarball. Nothing was changed."
    (cd "$work" && grep " $tarball\$" SHA256SUMS | sha256sum -c - >/dev/null 2>&1) \
        || die "Checksum mismatch: the download is corrupt. Nothing was changed."

    # only plain files and folders, only inside the archive
    tar -tzf "$work/$tarball" 2>/dev/null | grep -Eq '^/|(^|/)\.\.(/|$)' && die "The archive contains unsafe paths. Nothing was changed."
    tar -tvzf "$work/$tarball" 2>/dev/null | grep -Eq '^[lh]' && die "The archive contains links. Nothing was changed."
    mkdir "$work/x" && tar -xzf "$work/$tarball" -C "$work/x" --no-same-owner 2>/dev/null || die "Could not unpack the download."
    src=$work/x/xmb-quickshell
    [ -f "$src/xmb/shell.qml" ] || die "The download isn't a menu release. Nothing was changed."
    [ "$(head -n1 "$src/VERSION" 2>/dev/null | tr -d '[:space:]')" = "$ver" ] || die "The download's version doesn't match its release. Nothing was changed."

    rm -rf "$core.new"; mkdir "$core.new" && cp -r "$src"/xmb/. "$core.new"/ && cp "$src/VERSION" "$core.new/VERSION" \
        || die "Could not stage the new version. Nothing was changed."
    find "$core.new" \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} +
    [ -f "$core.new/xmb-viz" ] && chmod +x "$core.new/xmb-viz"
    for f in "$core.new"/*.sh; do sh -n "$f" 2>/dev/null || die "A script in the download is broken ($(basename "$f")). Nothing was changed."; done

    was_running=0; running && was_running=1
    rm -rf "$core.prev"
    mv "$core" "$core.prev" || die "Could not move the old version aside. Nothing was changed."
    mv "$core.new" "$core" || { mv "$core.prev" "$core"; die "Could not install the new version. Nothing was changed."; }

    if [ "$was_running" = 1 ] && [ -z "${XMB_NO_RESTART:-}" ]; then
        if restart_menu; then
            rm -f "$cache/skip"
            note "Updated to version $ver. Roll back any time from Settings > Updates."
        else
            swap_with_prev
            echo "$tag" > "$cache/skip"
            restart_menu || true
            die "Version $ver did not start, so version $cur is back. (Details: $cache/qs.log)"
        fi
    else
        rm -f "$cache/skip"
        note "Updated to version $ver. Restart the menu to use it:  qs kill -c $base; qs -c $base"
    fi
}

cmd_rollback() {
    [ -L "$core" ] && die "$core is a symlink; not touching it."
    [ -d "$core.prev" ] || die "There is no previous version to go back to."
    from=$(current); to=$(prev_version)
    was_running=0; running && was_running=1
    swap_with_prev || die "Could not swap versions."
    if [ "$was_running" = 1 ] && [ -z "${XMB_NO_RESTART:-}" ]; then
        restart_menu || note "Switched to ${to:-the previous version}, but the menu did not come back up. Start it with: qs -c $base"
    fi
    note "Now on version ${to:-?} (was $from). Run rollback again to switch back."
}

cmd_check() {
    if [ "${1:-}" = --force ]; then refresh force; else refresh; fi
    cur=$(current)
    if [ "$(cached ok)" != 1 ]; then say "Could not reach GitHub to check for updates (version $cur is installed)."; exit 1; fi
    if v=$(available); then say "Update available: $v (you have $cur). Apply it from Settings > Updates."
    else say "You're up to date (version $cur)."; fi
}

cmd_status() {
    say "installed:  $(current)"
    t=$(cached tag); say "latest seen: ${t:-unknown}"
    p=$(prev_version); say "previous:   ${p:-none}"
}

cmd_provider() {
    cur=$(current)
    [ "${XMB_SETTING_CHECK:-true}" = false ] || refresh 2>/dev/null
    S='sh \"$XMB_CORE/update.sh\"'
    kids=''; badge=''; pill=''
    if v=$(available); then
        kids="{\"label\":\"Update to $v\",\"sub\":\"you have $cur\",\"pill\":{\"text\":\"new\",\"color\":\"#7dffb0\"},\"dot\":{\"color\":\"#7dffb0\",\"pulse\":true},\"cmd\":\"setsid $S apply\"}"
        pill=",\"pill\":{\"text\":\"update\",\"color\":\"#7dffb0\"}"
        badge=",\"badge\":{\"count\":1,\"color\":\"#7dffb0\",\"pulse\":true}"
    else
        kids="{\"label\":\"You're up to date\",\"sub\":\"version $cur\",\"cmd\":\"true\"}"
    fi
    kids="$kids,{\"label\":\"Check for updates now\",\"output\":\"notify\",\"cmd\":\"$S check --force\"}"
    p=$(prev_version)
    [ -z "$p" ] || kids="$kids,{\"label\":\"Roll back to $p\",\"cmd\":\"setsid $S rollback\"}"
    printf '{"items":[{"label":"Updates","sub":"version %s","children":[%s]%s}]%s}\n' "$cur" "$kids" "$pill" "$badge"
}

case "${1:-}" in
    check)    shift; cmd_check "${1:-}" ;;
    apply)    cmd_apply ;;
    rollback) cmd_rollback ;;
    status)   cmd_status ;;
    provider) cmd_provider ;;
    *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
