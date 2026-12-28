#!/bin/sh
# Stores your API key in the system keyring. You type it here, in the terminal; it is never written to a file.
name=${XMB_SETTING_KEYNAME:-openai}
echo "Paste your API key for \"$name\" and press Enter (nothing is shown as you type)."
if secret-tool store --label="XMB menu: $name API key" service xmb account "$name"; then
    echo "Saved."
else
    echo "Could not save the key."
fi
printf 'Press Enter to close. '; read -r _
