# XMB menu for Quickshell

A PlayStation-style crossbar menu (Apps, Games, Files, Media with a now-playing card and audio-reactive
waves, Settings, Power) drawn with [Quickshell](https://quickshell.org).

## Steam Deck

In **Desktop Mode**, open a terminal and run:

```sh
tar xzf xmb-quickshell-*.tar.gz && cd xmb-quickshell
./deck-install.sh
```

That's all. It creates an Arch Linux container with Distrobox (included in SteamOS 3.5+), installs Quickshell and the
font inside it, installs the menu, and starts it. Nothing on the read-only system partition is touched, and no root
password is needed. The menu starts automatically at login and launches apps and games on the host.

Open it with `xmb-menu toggle`. To get a key for it, either re-run with `./deck-install.sh --bind-super-x`
(takes effect after you log out and in), or add one in *System Settings > Shortcuts > Add New > Command or Script*.

Requirements: SteamOS 3.5 or newer (for Distrobox and Podman), an internet connection for the first install
(about 150 MB), and a Wayland Desktop Mode session. Newer SteamOS versions use Wayland by default.
It does not work in Game Mode, which can't host overlay windows like this.

Remove it with `./deck-install.sh --uninstall` (add `--remove-container` to delete the container too).

## Other Linux desktops

```sh
tar xzf xmb-quickshell-*.tar.gz && cd xmb-quickshell
./install.sh --check     # see what's missing
./install.sh             # copies to ~/.config/quickshell/xmb (backs up an existing copy)
```

Then start it with your session and bind a key (the installer prints examples for Hyprland, sway, niri and KDE):

```
autostart:  qs -c xmb
toggle:     qs -c xmb ipc call xmb toggle
```

Other IPC calls: `reveal`, `hide`, `isOpen`, `goto <n>`. (`show` exists but the `qs` CLI intercepts that word, so use `reveal`.)

Keys inside the menu: arrows / WASD / hjkl to move, Enter to open, Esc or Backspace to go back,
P / N / B for play-pause / next / previous, Delete twice to close the selected window (Hyprland).

## Dependencies

| | What | Notes |
| --- | --- | --- |
| **Required** | `quickshell` (built with Qt 6, including its Wayland, Mpris and Hyprland modules) | Packaged on Arch (`quickshell`), Fedora (Copr `errornointernet/quickshell`), Nix, Gentoo (GURU). Elsewhere build it from source. |
| **Required** | A Wayland compositor with the `wlr-layer-shell` protocol | Hyprland, sway, niri, river, labwc, KDE Plasma (Wayland). **Not GNOME** (Mutter lacks it) and not X11. |
| **Required** | JetBrainsMono Nerd Font | The category icons are Nerd Font glyphs. |
| **Required** | `sh`, `systemctl` | Suspend, Restart, Shut Down use systemd. |
| **Required** | A GPU path for Qt Quick (OpenGL or Vulkan) | The waves are a shader. |
| Optional | `parec` (`pulseaudio-utils` / `pipewire-pulse`) | Audio-reactive waves. The release tarball includes a native helper; a source checkout falls back to `python3` + `numpy`, or builds the helper if `cc` exists. |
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

## Plugins and AI connectors

Everything beyond the built-in categories is a plugin: a folder with a `plugin.json` and scripts, in
`~/.config/xmb/plugins/`. Manage them in the menu under **Settings > Plugins** (enable, disable, change settings).
Shipped plugins: connectors for **Claude Code**, **Ollama** (local models), **Codex CLI** and the **OpenAI API**
(your own key, kept in the system keyring), plus small examples (Jellyfin, Aeri, containers). The AI connectors turn
themselves on when their CLI is installed; the OpenAI one is off until you enable it and tells you before it first
contacts a server.

"Ask…" items open a text box and show the answer in a panel inside the menu. Nothing from your screen, clipboard
or files is ever attached, and the menu never passes flags that skip an agent's approval prompts.
The Ollama and OpenAI connectors need `curl` and `jq` (the Deck installer adds them to the container).

Writing a plugin: see [docs/PLUGIN_API.md](docs/PLUGIN_API.md), copy one from `xmb/plugins/`, and check it with
`python3 xmb/plugin-check.py <folder>`. `tests/run.sh` runs the test suite (mock servers and fake CLIs, no network).

## How it's built

- `xmb/shell.qml` is the whole UI. `xmb/detect.sh` reports which tools exist; `xmb/games.sh` lists Steam games.
- The wave background is a fragment shader (`shaders/waves.frag`, compiled to `waves.frag.qsb`, which is committed so
  users never need Qt's shader tools).
- `src/viz.c` is the audio-spectrum helper (it matches `xmb/viz.py` output exactly). `./build.sh` builds it and
  recompiles the shader; `./package.sh` produces `dist/xmb-quickshell-<version>.tar.gz`.
- The Windows list refreshes from Hyprland's event stream instead of polling.
- Pushing a `v*` tag makes GitHub Actions build and publish the tarball (see `.github/workflows/release.yml`).

## Remove

`./install.sh --uninstall` (your `custom.json` is kept).

## Status

Developed and used on Arch (CachyOS) with Hyprland. The Steam Deck installer has been run end to end against a
stand-in for Distrobox, not on a real Deck; other compositors and distros are handled by detection logic that
has only been exercised by simulating the environment. Please report anything that misbehaves.

## Licence

MIT, see [LICENSE](LICENSE).
