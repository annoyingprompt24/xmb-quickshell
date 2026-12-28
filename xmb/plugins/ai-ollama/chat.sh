#!/bin/sh
# Interactive Ollama chat in a terminal, using your default model or the first installed one.
model=${XMB_SETTING_MODEL:-$(ollama list 2>/dev/null | awk 'NR==2 {print $1}')}
if [ -z "$model" ]; then
    echo "No models installed. Install one with: ollama pull <model>"
    read -r _
    exit 1
fi
exec ollama run "$model"
