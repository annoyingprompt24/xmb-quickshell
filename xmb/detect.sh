#!/bin/sh
# Prints key=value lines describing what this system has. shell.qml reads them at startup
# and only shows menu entries whose tool is installed. Values are shell commands.
have() { command -v "$1" >/dev/null 2>&1; }
first() { for c in "$@"; do if have "$c"; then echo "$c"; return; fi; done; }
out() { [ -n "$2" ] && printf '%s=%s\n' "$1" "$2"; }

cfg=${XDG_CONFIG_HOME:-$HOME/.config}

# Which compositor are we under? (env vars are inherited from the session)
if [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ]; then comp=hyprland
elif [ -n "$NIRI_SOCKET" ]; then comp=niri
elif [ -n "$SWAYSOCK" ]; then comp=sway
else comp=$(printf '%s' "${XDG_CURRENT_DESKTOP:-unknown}" | tr 'A-Z' 'a-z' | cut -d: -f1)
fi
out compositor "$comp"
# Hyprland's Lua config (0.5x+) changed the dispatcher syntax; classic configs use the old one.
[ -f "$cfg/hypr/hyprland.lua" ] && out hypr_lua 1

out filemanager "$(first thunar dolphin nautilus nemo pcmanfm-qt pcmanfm caja xdg-open)"
out mixer       "$(first pavucontrol pwvucontrol)"

# Terminal, as a command prefix that takes the program to run after it (used as $XMB_TERMINAL by plugins)
if have kitty; then out terminal "kitty -e"
elif have alacritty; then out terminal "alacritty -e"
elif have foot; then out terminal "foot"
elif have wezterm; then out terminal "wezterm start --"
elif have konsole; then out terminal "konsole -e"
elif have gnome-terminal; then out terminal "gnome-terminal --"
elif have xfce4-terminal; then out terminal "xfce4-terminal -x"
elif have xterm; then out terminal "xterm -e"
fi

# Screenshot: a full command line
if have spectacle; then out screenshot "spectacle -r"
elif have flameshot; then out screenshot "flameshot gui"
elif have gnome-screenshot; then out screenshot "gnome-screenshot -a"
elif have grim && have slurp; then
  if have swappy; then out screenshot 'grim -g "$(slurp)" - | swappy -f -'
  elif have wl-copy; then out screenshot 'grim -g "$(slurp)" - | wl-copy'
  else out screenshot 'grim -g "$(slurp)" "$HOME/screenshot-$(date +%s).png"'
  fi
fi

# Connection settings
if have nm-connection-editor; then out network nm-connection-editor
elif have systemsettings; then out network "systemsettings kcm_networkmanagement"
elif have gnome-control-center; then out network "gnome-control-center network"
fi
if have blueman-manager; then out bluetooth blueman-manager
elif have systemsettings; then out bluetooth "systemsettings kcm_bluetooth"
elif have gnome-control-center; then out bluetooth "gnome-control-center bluetooth"
fi

# Lock screen
if have hyprlock; then out lock hyprlock
elif have swaylock; then out lock swaylock
elif have loginctl; then out lock "loginctl lock-session"
fi

# Log out depends on the compositor
case "$comp" in
  hyprland) if [ -f "$cfg/hypr/hyprland.lua" ]; then out logout "hyprctl dispatch 'hl.dsp.exit()'"
            else out logout "hyprctl dispatch exit"; fi ;;
  niri) out logout "niri msg action quit --skip-confirmation" ;;
  sway) out logout "swaymsg exit" ;;
  kde|plasma) have qdbus6 && out logout "qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout" ;;
  *) have loginctl && out logout 'loginctl terminate-session "$XDG_SESSION_ID"' ;;
esac

# Steam: native, else Flatpak
if have steam; then out steam steam
elif have flatpak && flatpak info com.valvesoftware.Steam >/dev/null 2>&1; then out steam "flatpak run com.valvesoftware.Steam"
fi
