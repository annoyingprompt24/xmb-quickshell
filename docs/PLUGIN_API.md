# Plugin API, version 1

Implemented in v0.3.0. A plugin adds entries or a whole category to the menu. It is a folder with a `plugin.json`
and any scripts it needs. Plugins are data plus scripts: no QML, no code loaded into the menu process.

Check a plugin with `python3 xmb/plugin-check.py <folder>`: it validates the manifest and lists every command the plugin can run.

## Where plugins live

| Path | What |
| --- | --- |
| `<core>/plugins/<name>/` | Examples and connectors shipped with the menu. A shipped plugin is on only if its manifest says `"enabledByDefault": true` or you enable it. |
| `~/.config/xmb/plugins/<name>/` | Your plugins. On as soon as the folder exists. A folder here replaces a shipped one with the same name. |
| `~/.config/xmb/plugins.enabled` / `plugins.disabled` | One plugin name per line. Edited by **Settings > Plugins > (plugin) > Enable / Disable**, or by hand. `disabled` wins. |
| `~/.config/xmb/settings/<name>.env` | Saved plugin settings, one `KEY=value` per line. |

The core is replaced on update; `~/.config/xmb/` is never touched by an update.

## `plugin.json`

```json
{
  "api": 1,
  "name": "containers",
  "title": "Containers",
  "version": "1.0.0",
  "enabledByDefault": false,
  "category": { "name": "Containers", "glyph": "X", "position": "before:Power" },
  "requires": { "commands": ["podman"], "compositor": ["any"] },
  "runs": "host",
  "items": [ { "label": "Open Cockpit", "cmd": "xdg-open http://localhost:9090" } ],
  "provider": { "command": ["sh", "list.sh"], "interval": 3, "timeout": 5 },
  "settings": { "runtime": { "type": "choice", "label": "Runtime", "choices": ["podman", "docker"], "default": "podman" } }
}
```

| Field | Required | Meaning |
| --- | --- | --- |
| `api` | yes | Integer. Must be `1`; otherwise the plugin is skipped and the reason is logged and shown in Settings > Plugins. |
| `name` | yes | Unique id, `[a-z0-9-]+`, and the same as the folder name. |
| `title`, `version` | no | Shown in listings. |
| `enabledByDefault` | no | Shipped plugins only. Default `false`. |
| `category` | yes | `name` (an existing name adds to that category; a new name creates one), `glyph` (a Nerd Font character), `position` (`after:X` / `before:X`). With no `position` a new category goes just before Power; with a `position` whose target is missing it goes last. |
| `requires.commands` | no | Every command must exist or the plugin hides itself (reason: "needs X"). Checked where the plugin runs (see `runs`). |
| `requires.compositor` | no | `hyprland`, `sway`, `niri`, `kde`, ... or `any` (default). |
| `runs` | no | `host` (default) or `container`. On the Steam Deck the menu runs in a container and runs commands on the host by default; use `container` for plugins that need tools the installer put in the container (`curl`, `jq`). Items and providers can override it with their own `runs`. |
| `items` | no | Static items (below). |
| `provider` | no | A command whose stdout supplies items on a schedule (below). |
| `settings` | no | Typed values the user can change (below). |

## Items

| Field | Meaning |
| --- | --- |
| `label` | Text. Required. |
| `sub` | Smaller second line. |
| `icon` | Icon-theme name. |
| `cmd` | Shell command, run with `sh -c` in the plugin's folder. |
| `children` | A nested list of items (a submenu). Up to 4 levels. |
| `pill` | `{ "text": "Working", "color": "#3fd6ea" }` badge at the end of the row. |
| `dot` | `{ "color": "#7dffb0", "pulse": true }` status dot. |
| `close` | `{ "cmd": "..." }` run when the user presses Delete twice on the row. |
| `input` | `{ "prompt": "New task" }`: the menu asks for a line of text and runs `cmd` with it in `$XMB_INPUT`. Needs a `cmd`. |
| `output` | What to do with the command's stdout: `notify`, `clipboard`, or `panel` (a scrollable plain-text view inside the menu, 256 KB cap). Without it the command is fire-and-forget. |
| `runs` | `host` or `container`, overriding the plugin's. |

An item needs a `cmd`, `children` or `input`. Colors must look like `#rrggbb` (or `#rrggbbaa`). Labels and `sub` are cut at 300 characters.

**Text is data.** Item text, including everything a provider returns, is displayed as plain text. It is never
executed, never interpolated into a command by the menu, and never interpreted as markup. If *your* provider puts
a value into a `cmd`, it must make sure the value is safe first (the shipped providers only accept names made of
`[A-Za-z0-9._:/-]`).

## Providers

`provider.command` is run while the menu is open, every `interval` seconds (default 3, minimum 1), and is stopped
after `timeout` seconds (default 5). It prints one JSON document:

```json
{
  "items": [ { "label": "llama3", "sub": "4.7 GB", "pill": { "text": "loaded" } } ],
  "badge": { "count": 2, "color": "#ffc933", "pulse": true }
}
```

`badge` is optional and appears on the category's icon. Up to 200 items are used. If a run fails, times out or
prints something that isn't valid JSON, the previous good result stays on screen and a warning is logged; a
provider can never break the menu. Exit non-zero to say "keep what you had".

## Environment

Every plugin command gets: `XMB_API`, `XMB_PLUGIN_DIR`, `XMB_CORE` (the menu's folder), `XMB_CONFIG_DIR`,
`XMB_COMPOSITOR`, `XMB_TERMINAL` (a terminal command prefix such as `kitty -e`, so `$XMB_TERMINAL htop` works),
`XMB_SETTING_<NAME>` for each setting, and `XMB_INPUT` for items with `input`.

## Settings

`settings` declares values of type `string`, `bool`, `int` or `choice` (with `choices`), each with an optional
`label` and `default`. Under **Settings > Plugins > (plugin)** the user can change them: a choice shows its options,
a bool toggles, a string or int opens the text box. Values are saved by `xmb/setting.sh` and passed to commands as
`XMB_SETTING_<NAME>` (names upper-cased). Settings never hold secrets.

## Secrets

A plugin that needs a key stores it in the system keyring with `secret-tool`; a setting holds only the entry's
name. The menu never reads or stores secrets. A setup item runs `secret-tool store` in a terminal so the key is
typed there, not in the menu and not in a file. A plugin should hand the key to `curl` on stdin (`-K -`), not on
a command line.

## Trust model

Plugins run arbitrary commands as you. There is no sandbox, and there is no plugin downloading: you install one by
putting a folder in place. Read a plugin before enabling it; `plugin-check.py` prints every command it will run.

## Versioning

`api` is a single integer. Adding optional fields does not change it; removing a field or changing its meaning
does. A plugin outside the supported range is skipped with a logged reason, never fatal.

## Not in version 1

Custom UI or QML, hooks on menu open/close, theming, plugin downloading, Markdown rendering in the panel, chat
history for follow-up questions. Each can be added later without breaking version 1.

---

# AI connectors

Each AI agent the menu can talk to is an ordinary plugin whose category is **AI**. There is no separate mechanism:
a plugin named `ai-<agent>` adds its items to the shared AI category, so several connectors sit side by side.
Shipped connectors that need a CLI turn themselves on when the CLI is installed (`requires.commands`); the one
that sends text over the network is off until you enable it (Settings > Plugins).

| Plugin | What it gives you | How | Verified |
| --- | --- | --- | --- |
| `ai-claude-code` | New agent… (asks for a task), Claude, Agent dashboard, a live list of background agents with status pills, Delete twice to stop one, a badge when an agent needs you | `claude agents --json --all`, `claude --bg`, `claude attach/stop/rm` | The CLI interface is the one the menu has always used. The provider is tested against a fake `claude`. |
| `ai-ollama` | Ask Ollama… (answer in the panel), New Ollama chat, installed models with loaded/default marks, Enter sets the default model | Local server (`/api/tags`, `/api/ps`, `/api/chat`); `ollama run` for the chat | Tested against a mock server shaped like those endpoints. The endpoints come from third-party docs; **not yet run against a real Ollama.** |
| `ai-codex` | Ask Codex… (answer in the panel), New Codex session | `codex exec "<prompt>"`, which reuses the CLI's saved login | Tested against a fake `codex`. **Not yet run against the real CLI.** |
| `ai-openai` | Ask OpenAI…, Set API key… | HTTPS chat completions at a configurable address (works with any OpenAI-compatible server); key from the keyring | Tested against a mock server. The request format is from memory: **not yet run against the real API.** |

Safety defaults for connectors:

- **No permission bypass.** The menu never passes flags that skip an agent's approval prompts. If you want one, you
  put it in your own plugin; the shipped ones don't suggest it.
- **Remote connectors say so.** `ai-openai` shows a notice the first time it would contact a given server and sends
  nothing on that first request. The local connectors don't need one.
- **No ambient context.** Nothing from your screen, clipboard or files is attached to a prompt. A connector only
  sees what you type.
- **Keys stay in the keyring**, never in JSON, logs or the process list.

## Writing a connector

Copy `xmb/plugins/ai-ollama/`. A connector is a manifest with `"category": {"name": "AI", ...}`, an `Ask…` item
(`input` + `cmd` + `"output": "panel"`) whose script reads `$XMB_INPUT` and prints the answer, and optionally a
provider for a live list. Keep unsafe values out of `cmd` strings.

## Automation (for tests and scripts)

`qs -c xmb ipc call xmb <function>` supports `toggle`, `reveal`, `hide`, `isOpen`, `goto <n>`, plus
`focusCategory <n>` (select a category without showing the menu), `categoryIndex <name>`, `itemLabels`, `select <n>`,
`activateSel`, `backSel`, `closeSel`, `inputActive`, `submit <text>`, `panelText` and `refresh` (re-run providers and
re-scan plugins). `tests/run.sh` uses these.
