#!/bin/sh
# Installs the XMB menu for Quickshell into ~/.config/quickshell/xmb.
#   ./install.sh              install (backs up an existing copy)
#   ./install.sh --check      only report what's installed / missing
#   ./install.sh --uninstall  remove it (your ~/.config/xmb/custom.json is kept)
#   ./install.sh --files-only copy the files only (used by deck-install.sh; no dependency check)
set -e

cfg=${XDG_CONFIG_HOME:-$HOME/.config}
dest=$cfg/quickshell/xmb
here=$(cd "$(dirname "$0")" && pwd)

have() { command -v "$1" >/dev/null 2>&1; }
ok()   { printf '  [ok]      %s\n' "$1"; }
miss() { printf '  [missing] %s\n' "$1"; }
opt()  { printf '  [optional] %s\n' "$1"; }

distro=unknown
[ -r /etc/os-release ] && distro=$(. /etc/os-release; echo "${ID:-unknown} ${ID_LIKE:-}")

hint_quickshell() {
    case " $distro " in
        *" arch "*|*" cachyos "*|*" manjaro "*|*" endeavouros "*) echo "    sudo pacman -S quickshell" ;;
        *" fedora "*) echo "    sudo dnf copr enable errornointernet/quickshell && sudo dnf install quickshell" ;;
        *" nixos "*)  echo "    nix profile install nixpkgs#quickshell   (or programs.quickshell in your config)" ;;
        *" gentoo "*) echo "    enable the GURU overlay, then: emerge gui-apps/quickshell" ;;
        *) echo "    not packaged for your distro as far as this script knows: build it from"
           echo "    https://quickshell.org (see its 'Installation' page; Qt6 required)" ;;
    esac
}
hint_font() {
    case " $distro " in
        *" arch "*|*" cachyos "*|*" manjaro "*|*" endeavouros "*) echo "    sudo pacman -S ttf-jetbrains-mono-nerd" ;;
        *" fedora "*) echo "    sudo dnf install jetbrains-mono-fonts   (then get the Nerd Font build from nerdfonts.com)" ;;
        *) echo "    download JetBrainsMono.zip from https://www.nerdfonts.com/font-downloads and unzip into ~/.local/share/fonts, then run fc-cache -f" ;;
    esac
}

check() {
    echo "Dependencies ($distro):"
    problems=0
    if have qs; then ok "quickshell ($(command -v qs))"; else miss "quickshell (required)"; hint_quickshell; problems=1; fi
    if fc-list 2>/dev/null | grep -qi 'JetBrainsMono Nerd'; then ok "JetBrainsMono Nerd Font"
    else miss "JetBrainsMono Nerd Font (required: the category icons are Nerd Font glyphs)"; hint_font; problems=1; fi
    have sh && have systemctl && ok "systemd (suspend / reboot / power off)" || opt "systemctl not found: Suspend, Restart and Shut Down won't work"
    if have python3 && python3 -c 'import numpy' 2>/dev/null && have parec; then ok "audio visualizer (python3 + numpy + parec)"
    else opt "audio visualizer needs python3, numpy and parec (pulseaudio-utils / pipewire-pulse); without them the waves stay still"; fi
    if have steam || { have flatpak && flatpak info com.valvesoftware.Steam >/dev/null 2>&1; }; then ok "Steam (Games category)"
    else opt "Steam: the Games category lists Steam games and other desktop games"; fi

    echo "Session:"
    if [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ]; then ok "Hyprland (Windows category enabled)"; comp=hyprland
    elif [ -n "$NIRI_SOCKET" ]; then ok "niri"; comp=niri
    elif [ -n "$SWAYSOCK" ]; then ok "sway"; comp=sway
    else comp=$(printf '%s' "${XDG_CURRENT_DESKTOP:-unknown}" | tr 'A-Z' 'a-z' | cut -d: -f1); ok "${XDG_CURRENT_DESKTOP:-unknown desktop}"; fi
    case "$comp" in
        gnome|ubuntu|unity) miss "GNOME's compositor (Mutter) doesn't support the layer-shell protocol the menu needs"; problems=1 ;;
    esac
    [ "${XDG_SESSION_TYPE:-}" = x11 ] && { miss "you are on an X11 session: Quickshell needs Wayland"; problems=1; }
    return 0
}

keybind_help() {
    echo
    echo "Start it with your session and bind a key to toggle it:"
    echo "  autostart:  qs -c xmb"
    echo "  toggle:     qs -c xmb ipc call xmb toggle"
    echo "  Examples:"
    echo "    Hyprland (classic):  exec-once = qs -c xmb"
    echo "                         bind = SUPER, X, exec, qs -c xmb ipc call xmb toggle"
    echo "    Hyprland (Lua):      hl.exec_cmd(\"qs -c xmb\")  and  hl.bind(mod .. \" + X\", hl.dsp.exec_cmd(\"qs -c xmb ipc call xmb toggle\"))"
    echo "    sway:                exec qs -c xmb"
    echo "                         bindsym \$mod+x exec qs -c xmb ipc call xmb toggle"
    echo "    niri:                spawn-at-startup \"qs\" \"-c\" \"xmb\""
    echo "                         Mod+X { spawn \"qs\" \"-c\" \"xmb\" \"ipc\" \"call\" \"xmb\" \"toggle\"; }"
    echo "    KDE Plasma:          System Settings > Autostart: add 'qs -c xmb';"
    echo "                         System Settings > Shortcuts > Add Command with the toggle line"
    echo
    echo "Add your own entries in ${cfg}/xmb/custom.json (see README.md)."
}

case "${1:-}" in
    --check) check; exit 0 ;;
    --uninstall)
        rm -rf "$dest"
        echo "Removed $dest. Your custom entries in ${cfg}/xmb/ were left alone."
        exit 0 ;;
    --files-only) files_only=1 ;;
    "") ;;
    *) echo "Usage: $0 [--check|--uninstall|--files-only]" >&2; exit 1 ;;
esac

problems=0
[ -n "${files_only:-}" ] || check

[ -f "$here/xmb/shell.qml" ] || { echo "Run this from the extracted folder (xmb/shell.qml not found)." >&2; exit 1; }
if [ -e "$dest" ]; then
    bak="$dest.bak-$(date +%Y%m%d-%H%M%S)"
    mv "$dest" "$bak"
    echo "Existing config moved to $bak"
fi
mkdir -p "$dest" "$cfg/xmb"
cp -r "$here"/xmb/* "$dest"/
[ -f "$here/VERSION" ] && cp "$here/VERSION" "$dest/VERSION"
find "$dest" \( -name "*.sh" -o -name "*.py" \) -exec chmod +x {} +
[ -f "$dest/xmb-viz" ] && chmod +x "$dest/xmb-viz"
# no prebuilt helper shipped: build the native visualizer if there's a compiler, else the Python one is used
if [ ! -f "$dest/xmb-viz" ] && [ -f "$here/src/viz.c" ] && have cc; then
    cc -O2 -o "$dest/xmb-viz" "$here/src/viz.c" -lm 2>/dev/null && echo "Built native visualizer helper" || rm -f "$dest/xmb-viz"
fi
[ -e "$cfg/xmb/custom.json" ] || echo '{}' > "$cfg/xmb/custom.json"
echo
echo "Installed to $dest"
[ -n "${files_only:-}" ] && exit 0
[ "$problems" = 0 ] || echo "Fix the [missing] items above before starting it."
keybind_help
if have qs && [ -n "$WAYLAND_DISPLAY" ]; then
    echo
    echo "Try it now:  qs -c xmb &   then   qs -c xmb ipc call xmb toggle"
fi
