# XMB menu for Quickshell

A PlayStation-style crossbar menu (Apps, Games, Files, Media with a now-playing card and audio-reactive
waves, Settings, Power) drawn with [Quickshell](https://quickshell.org).

## Install

```sh
tar xzf xmb-portable-*.tar.gz && cd xmb-portable
./install.sh --check     # see what's missing
./install.sh             # copies to ~/.config/quickshell/xmb (backs up an existing copy)
```

Then start it with your session and bind a key (the installer prints examples for Hyprland, sway, niri and KDE):

```
autostart:  qs -c xmb
toggle:     qs -c xmb ipc call xmb toggle
```

Keys inside the menu: arrows / WASD / hjkl to move, Enter to open, Esc or Backspace to go back,
P / N / B for play-pause / next / previous, Delete twice to close the selected window (Hyprland).

## Dependencies

| | What | Notes |
| --- | --- | --- |
| **Required** | `quickshell` (built with Qt 6, including its Wayland, Mpris and Hyprland modules) | Packaged on Arch (`quickshell`), Fedora (Copr `errornointernet/quickshell`), Nix, Gentoo (GURU). Elsewhere build it from source. |
| **Required** | A Wayland compositor with the `wlr-layer-shell` protocol | Hyprland, sway, niri, river, labwc, KDE Plasma (Wayland). **Not GNOME** (Mutter lacks it) and not X11. |
| **Required** | JetBrainsMono Nerd Font | The category icons are Nerd Font glyphs. |
| **Required** | `sh`, `systemctl` | Suspend, Restart, Shut Down use systemd. |
| Optional | `python3` + `numpy` + `parec` (`pulseaudio-utils` or `pipewire-pulse`) | Audio-reactive waves. Without them the waves stay still. |
| Optional | Steam (native or Flatpak) | Fills the Games category with your installed games. |
| Optional | An MPRIS media player | Drives the Media card and the P / N / B keys. |
| Optional | `hyprctl` | Windows category and window switcher. Hyprland only; hidden elsewhere. |
| Optional | A file manager, `pavucontrol`/`pwvucontrol`, a screenshot tool, `nm-connection-editor`, `blueman-manager`, `hyprlock`/`swaylock` | Entries show up only for tools found at startup (see `xmb/detect.sh`). |

Desktop apps come from your `.desktop` files, so nothing needs configuring for them.

## Your own entries

Edit `~/.config/xmb/custom.json` (live-reloaded). A key matching a category adds to it; any other key makes a new category:

```json
{
  "Media":     [ { "label": "Jellyfin", "cmd": "jellyfin-tui" } ],
  "Shortcuts": [ { "label": "Websites", "children": [ { "label": "Example", "cmd": "xdg-open https://example.org" } ] } ]
}
```

`cmd` runs through `sh -c`. See `custom.example.json`.

## Remove

`./install.sh --uninstall` (your `custom.json` is kept).

## Status

Developed and used on Arch (CachyOS) with Hyprland. Other compositors and distros are handled by
detection logic that has only been exercised by simulating the environment, not on those desktops.
Please report anything that misbehaves.
