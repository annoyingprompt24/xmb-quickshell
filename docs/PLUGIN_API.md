# Plugin API, version 1 (draft)

Status: **draft for review.** Nothing in this document is implemented yet. It is written first because the manifest
format is the one thing that is hard to change after other people have plugins.

A plugin adds entries or a whole category to the menu. It is a folder containing a `plugin.json` and any scripts it
needs. Plugins are data plus scripts: no QML, no code loaded into the menu process.

## Where plugins live

| Path | What |
| --- | --- |
| `<core>/plugins/<name>/` | Examples shipped with the menu. Disabled unless listed in `~/.config/xmb/enabled.json`, except `ai`. |
| `~/.config/xmb/plugins/<name>/` | Your plugins. Enabled when present. A folder here overrides a shipped one of the same name. |

The core is replaced on update; `~/.config/xmb/` is never touched by an update.

## `plugin.json`

```json
{
  "api": 1,
  "name": "containers",
  "title": "Containers",
  "version": "1.0.0",
  "category": { "name": "Containers", "glyph": "\udb81\udf20", "position": "before:Power" },
  "requires": { "commands": ["podman"], "compositor": ["any"] },
  "runs": "host",
  "items": [ { "label": "Open Cockpit", "cmd": "xdg-open http://localhost:9090" } ],
  "provider": { "command": ["sh", "list.sh"], "interval": 3, "timeout": 5 },
  "settings": { "runtime": { "type": "choice", "choices": ["podman", "docker"], "default": "podman" } }
}
```

| Field | Required | Meaning |
| --- | --- | --- |
| `api` | yes | Integer. The core runs plugins whose `api` it supports and skips the rest with a logged reason. |
| `name` | yes | Unique id, `[a-z0-9-]+`. Also the folder name. |
| `title`, `version` | no | Shown in listings. |
| `category` | yes | `name` (an existing name adds to that category, a new name creates one), `glyph` (Nerd Font character), `position` (`after:X` / `before:X`; the end if X is missing). |
| `requires.commands` | no | Every command must exist, else the plugin hides itself. |
| `requires.compositor` | no | `hyprland`, `sway`, `niri`, `kde`, ... or `any` (default). |
| `runs` | no | `host` (default) or `container`. On the Steam Deck the menu runs in a container; commands run on the host unless this says otherwise. |
| `items` | no | Static items (see below). |
| `provider` | no | A command whose stdout supplies items on a schedule (see below). |
| `settings` | no | Typed values the user can change (see below). |

## Items

| Field | Meaning |
| --- | --- |
| `label` | Text. Required. Always rendered as plain text. |
| `sub` | Smaller second line. |
| `icon` | Icon-theme name. |
| `cmd` | Shell command run with `sh -c` when selected. |
| `children` | A nested list of items (a submenu). |
| `pill` | `{ "text": "Working", "color": "#3fd6ea" }` badge at the end of the row. |
| `dot` | `{ "color": "#7dffb0", "pulse": true }` status dot. |
| `close` | `{ "cmd": "..." }` run when the user presses Delete twice on the row. |
| `input` | `{ "prompt": "New task" }`: the menu asks for a line of text first and runs `cmd` with it in `$XMB_INPUT`. |
| `output` | What to do with the command's stdout: `none` (default), `notify`, `clipboard`, or `panel` (a scrollable plain-text view inside the menu, capped at 256 KB). |

Item text from a provider is **data**. It is displayed, never executed, interpolated into a command, or interpreted as markup.

## Providers

`provider.command` runs while the menu is open, every `interval` seconds (min 1), and is killed after `timeout`.
It prints one JSON document:

```json
{
  "items": [ { "label": "llama3", "sub": "4.7 GB", "pill": { "text": "loaded" } } ],
  "badge": { "count": 2, "color": "#ffc933", "pulse": true }
}
```

`badge` is optional and appears on the category icon. If a run fails, times out or prints invalid JSON, the previous
good result stays on screen and the failure is logged; a provider can never break the menu.

Environment given to every plugin command: `XMB_API`, `XMB_PLUGIN_DIR`, `XMB_COMPOSITOR`, `XMB_CONFIG_DIR`,
`XMB_SETTING_<NAME>` for each setting, and `XMB_INPUT` for items with `input`.

## Settings

`settings` declares typed values: `string`, `bool`, `int` or `choice`. The user's values live in
`~/.config/xmb/settings/<plugin>.json`; the core exposes them as environment variables and shows a **Settings > Plugins**
entry for each plugin that has any. Settings never hold secrets (see below).

## Secrets

A plugin that needs a key (an API token) stores it in the system keyring with `secret-tool`, and the setting holds
only the key's name. The core never reads or stores secrets. A setup item runs `secret-tool store` in a terminal so
the key is typed there, not in the menu or in a JSON file.

## Trust model

Plugins run arbitrary commands as you. There is no sandbox. Version 1 has no plugin downloading: you install one by
placing a folder. Read a plugin before you enable it. `plugin-check <folder>` validates the manifest and lists the
commands it will run.

## Versioning

`api` is a single integer. Adding optional fields does not change it; removing or changing the meaning of a field
does. The core states the range it supports and skips anything outside it.

## Not in version 1

Custom UI or QML, hooks on menu open/close, theming, plugin downloading, settings that depend on each other.
Each can be added later without breaking version 1.

---

# The `ai` plugin and connectors

The `ai` plugin is shipped with the menu and enabled by default. It gives an **AI** category and a **Connect an
agent…** item. Each agent it can talk to is a *connector*: a small JSON file in `connectors/`, or in
`~/.config/xmb/connectors/` for your own. Connectors use only the item and provider fields above.

## Connector manifest

```json
{
  "id": "ollama",
  "title": "Ollama (local)",
  "detect": { "commands": ["ollama"] },
  "ops": {
    "ask":    { "command": ["sh", "ask.sh"], "input": "Ask", "output": "panel" },
    "chat":   { "command": ["ollama", "run", "$XMB_SETTING_MODEL"], "terminal": true },
    "list":   { "command": ["sh", "models.sh"] }
  },
  "settings": { "model": { "type": "string", "default": "" } }
}
```

A connector supports any of four operations, and the menu shows only the ones it declares:

| Op | Meaning | Menu entry |
| --- | --- | --- |
| `ask` | One question in, text out. | **Ask…** (text field, answer in a panel) |
| `chat` | Start an interactive session. `terminal: true` opens it in your terminal. | **New chat** |
| `list` | A provider that prints running sessions or models as items. | Live rows with pills |
| `attach` / `stop` | Open or end an item from `list`. | Enter / Delete twice |

Connecting an agent means: the menu finds connectors whose `detect` succeeds, lists them under **Connect an
agent…**, and writes your choice to `~/.config/xmb/ai.json`. Everything else (default directory, model, effort) is
a connector setting.

## Connectors included as examples

| Connector | Ops | How it works | Status |
| --- | --- | --- | --- |
| `claude-code` | list, attach, stop, chat | `claude agents --json` for the live list, `claude attach/stop/rm`, new background tasks with `claude --bg`. This is the interface the menu already uses. | Verified (in use). |
| `ollama` | ask, chat, list | Local daemon on `http://localhost:11434`: `GET /api/tags` (installed models), `GET /api/ps` (loaded models), `POST /api/chat` (ask), or `ollama run` for an interactive chat. No key, nothing leaves the machine. | Endpoints taken from third-party docs; **verify against the official reference and a real install before release.** |
| `codex` | ask, chat | `codex exec "<prompt>"` for a non-interactive answer; it reuses the CLI's saved login. `codex` in a terminal for a chat. | Documented non-interactive mode; **not yet run.** |
| `openai-api` | ask | Direct HTTPS call to the OpenAI API with a key read from the keyring. Off until the user sets a key. | Request format from memory; **verify against the official reference.** |

Safety defaults for every connector:

- **No permission bypass.** The menu never passes flags that skip an agent's approval prompts. If you want one, you put it in your own settings; the menu won't suggest it.
- **Remote connectors say so.** `openai-api` (and any connector that sends text off the machine) shows a one-time notice before the first request. `ollama` does not need one.
- **No ambient context.** The menu does not attach your screen, clipboard or files to a prompt. A connector only sees what you type.
- **Keys stay in the keyring**, never in JSON, logs or the process list.

## Testing plan

Connectors that call a network API are tested against small local mock servers (shaped like the documented
endpoints), which exercises the connector scripts and the panel output but cannot prove the real service behaves
the same. Each connector's table row above says whether it has run against the real thing.

## Open questions

1. Should `panel` output render basic Markdown (bold, code blocks) or stay plain text? Plain is safer; chat answers read better with code blocks.
2. Should `ask` keep a short history per connector so follow-ups work, or stay one-shot in version 1?
3. Is `position` enough for ordering, or do you want categories reorderable by the user?
