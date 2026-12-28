#!/bin/sh
# One non-interactive Codex run (codex exec); uses the login the CLI already has.
# No approval-bypass flags are passed. If Codex refuses to run outside a repository,
# set the plugin's folder setting to a git repository.
dir=${XMB_SETTING_WORKDIR:-$HOME}
[ -d "$dir" ] || dir=$HOME
prompt=$XMB_INPUT
[ -n "$prompt" ] || { echo "Nothing to ask."; exit 1; }
case $prompt in -*) prompt=" $prompt" ;; esac
cd "$dir" || exit 1
exec codex exec "$prompt"
