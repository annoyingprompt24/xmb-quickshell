#!/bin/sh
# Starts a background Claude Code agent for the task typed in the menu ($XMB_INPUT).
# Uses the CLI's normal permission prompts; no bypass flags are passed.
export PATH="$HOME/.npm-global/bin:$HOME/.local/bin:$PATH"
dir=${XMB_SETTING_WORKDIR:-$HOME}
[ -d "$dir" ] || dir=$HOME
task=$XMB_INPUT
[ -n "$task" ] || exit 0
case $task in -*) task=" $task" ;; esac          # never let a task read as an option
name=$(printf '%s' "$task" | tr -cs 'A-Za-z0-9' '-' | cut -c1-24 | sed 's/^-//; s/-$//')
[ -n "$name" ] || name=agent
cd "$dir" || exit 1
if claude --bg -n "$name" "$task"; then
    notify-send "Agent started" "$name"
else
    notify-send -u critical "Agent failed to start" "$name"
fi
