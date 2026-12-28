#!/bin/sh
# One-step installer for the Steam Deck (SteamOS), run from Desktop Mode. No root needed.
#   ./deck-install.sh                   install
#   ./deck-install.sh --bind-super-x    also bind Super+X to the menu (KDE; takes effect after logging out and in)
#   ./deck-install.sh --uninstall       remove the menu (--remove-container also deletes the container)
#
# SteamOS's system partition is read-only and has no Quickshell package, so the menu runs inside an
# Arch Linux distrobox container (Distrobox and Podman ship with SteamOS 3.5+). It shares your home,
# display and audio, and starts apps and games on the host. Your system is not modified.
set -e

here=$(cd "$(dirname "$0")" && pwd)
bin=$HOME/.local/bin
apps=$HOME/.local/share/applications
autostart=${XDG_CONFIG_HOME:-$HOME/.config}/autostart
name=${XMB_CONTAINER:-xmb}
image=docker.io/library/archlinux:latest

say()  { printf '\n==> %s\n' "$1"; }
die()  { printf '\nERROR: %s\n' "$1" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

bind=""; uninstall=""; rmcontainer=""
for a in "$@"; do
    case "$a" in
        --bind-super-x) bind=1 ;;
        --uninstall) uninstall=1 ;;
        --remove-container) rmcontainer=1 ;;
        *) die "Unknown option $a (see the top of this script)" ;;
    esac
done

if [ -n "$uninstall" ]; then
    say "Removing the menu"
    "$bin/xmb-menu" stop 2>/dev/null || true
    rm -f "$bin/xmb-menu" "$apps/xmb-menu-toggle.desktop" "$autostart/xmb-menu.desktop"
    "$here/install.sh" --uninstall 2>/dev/null || true
    [ -n "$rmcontainer" ] && have distrobox && distrobox rm -f "$name" || true
    echo "Done. Your custom entries in ~/.config/xmb/ were kept."
    [ -n "$rmcontainer" ] || echo "The '$name' container is still there; remove it with: ./deck-install.sh --uninstall --remove-container"
    exit 0
fi

say "Checking the system"
[ -r /etc/os-release ] && . /etc/os-release
[ "${ID:-}" = steamos ] || echo "Note: this is '${ID:-unknown}', not SteamOS. It should still work anywhere Distrobox runs."
have distrobox || die "distrobox not found. SteamOS 3.5+ includes it; update SteamOS, or install Distrobox for your user (https://distrobox.it)."
have podman    || have docker || die "podman not found. SteamOS 3.5+ includes it."
if [ "${XDG_SESSION_TYPE:-}" != wayland ]; then
    echo "WARNING: this session is '${XDG_SESSION_TYPE:-unknown}', not Wayland. The menu needs a Wayland session."
    echo "         Newer SteamOS versions use Wayland in Desktop Mode by default; update SteamOS if yours doesn't."
fi
[ -f "$here/xmb/shell.qml" ] || die "Run this from the extracted folder (xmb/shell.qml not found)."

say "Creating the '$name' container (downloads about 150 MB the first time)"
if distrobox list 2>/dev/null | awk -F'|' 'NR>1 {gsub(/ /,"",$2); print $2}' | grep -qx "$name"; then
    echo "Container '$name' already exists, reusing it."
else
    distrobox create --yes --name "$name" --image "$image"
fi

say "Installing Quickshell, the font and audio/graphics libraries inside it (a few minutes)"
distrobox enter --no-tty -n "$name" -- sudo pacman -Syu --noconfirm --needed \
    quickshell ttf-jetbrains-mono-nerd libpulse vulkan-radeon curl jq libsecret

say "Installing the menu"
"$here/install.sh" --files-only
mkdir -p "$bin" "$apps" "$autostart"
cp "$here/deck/xmb-menu" "$bin/xmb-menu"
chmod +x "$bin/xmb-menu"
case ":$PATH:" in *":$bin:"*) ;; *) echo "Note: $bin is not on your PATH; open a new terminal or add it." ;; esac

cat > "$apps/xmb-menu-toggle.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=XMB Menu (toggle)
Comment=Show or hide the crossbar menu
Exec=$bin/xmb-menu toggle
Icon=view-grid-symbolic
Terminal=false
Categories=Utility;
EOF
cat > "$autostart/xmb-menu.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=XMB Menu
Comment=Start the crossbar menu service at login
Exec=$bin/xmb-menu start
Terminal=false
X-KDE-autostart-after=panel
EOF
update-desktop-database -q "$apps" 2>/dev/null || true

if [ -n "$bind" ]; then
    say "Binding Super+X"
    if have kwriteconfig6; then
        kwriteconfig6 --file kglobalshortcutsrc --group services --group xmb-menu-toggle.desktop --key _launch "Meta+X"
        echo "Done. Log out and back in (or reboot) for the shortcut to take effect."
    else
        echo "kwriteconfig6 not found; bind it by hand (see below)."
    fi
fi

say "Starting it"
"$bin/xmb-menu" start && echo "Running." || echo "It did not start; see \${XDG_RUNTIME_DIR}/xmb-menu.log"

cat <<EOF

Installed. The menu starts automatically at login.

Open it with:   xmb-menu toggle
Add a shortcut: System Settings > Shortcuts > Add New > Command or Script, command: $bin/xmb-menu toggle
                (or re-run this installer with --bind-super-x)
Your own entries: ~/.config/xmb/custom.json
It only works in Desktop Mode (Game Mode can't host overlays like this).
EOF
