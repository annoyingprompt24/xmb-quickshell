// XMB-style crossbar menu for Quickshell. Run: qs -c xmb   Toggle: qs -c xmb ipc call xmb toggle
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris

ShellRoot {
    id: shell
    property bool open: false

    IpcHandler {
        target: "xmb"
        function toggle(): void { shell.open = !shell.open }
        // `show` is swallowed by the qs CLI (it prints the target listing), so use reveal
        function show(): void { shell.open = true }
        function reveal(): void { shell.open = true }
        function hide(): void { shell.open = false }
        function isOpen(): bool { return shell.open }       // qs -c xmb ipc call xmb isOpen
        function closeSel(): void { root.closeItem() }
        function activateSel(): void { root.activate() }
        function backSel(): void { root.back() }
        function select(n: int): void { var s2 = root.sel.slice(); s2[root.cat] = n; root.sel = s2 }
        function goto(n: int): void { root.cat = Math.max(0, Math.min(shell.categories.length - 1, n)); shell.open = true }
        // automation / testing helpers
        function submit(text: string): void { root.submitInput(text) }
        function inputActive(): bool { return shell.inputItem !== null }
        function panelText(): string { return shell.panel.visible ? shell.panel.text : "" }
        function focusCategory(n: int): void { root.cat = Math.max(0, Math.min(shell.categories.length - 1, n)) }   // no overlay
        function refresh(): void { shell.kick++; if (!pluginsProc.running) pluginsProc.running = true }
        function categoryIndex(name: string): int { return shell.categories.findIndex(c => c.name === name) }
        function itemLabels(): string { return JSON.stringify(root.currentItems.map(i => i.label)) }
    }

    // ---- data -------------------------------------------------------
    // Games = Steam library + any other launcher entry categorised as a game; Apps = everything else
    function isGame(e) {
        var c = e.categories || []
        if (c.indexOf("Game") < 0) return false
        var notGames = ["Utility", "PackageManager", "Network", "FileTransfer"]
        for (var i = 0; i < notGames.length; i++) if (c.indexOf(notGames[i]) >= 0) return false
        return true
    }
    function isSteamShortcut(e) { return (e.execString || "").indexOf("steam://rungameid") >= 0 }
    function byLabel(a, b) { return a.label.toLowerCase().localeCompare(b.label.toLowerCase()) }

    property var appItems: {
        var list = DesktopEntries.applications.values.filter(e => !e.noDisplay && !isGame(e) && !isSteamShortcut(e))
        list.sort((a, b) => a.name.localeCompare(b.name))
        return list.map(e => ({ label: e.name, icon: e.icon, entry: e }))
    }
    property var steamItems: []
    property var gameItems: {
        var other = DesktopEntries.applications.values.filter(e => !e.noDisplay && isGame(e) && !isSteamShortcut(e))
                        .map(e => ({ label: e.name, icon: e.icon, entry: e }))
        return steamItems.concat(other).sort(byLabel)
    }

    // ---- music: any MPRIS player (Spotify, Firefox, mpv, jellyfin-tui, ...) + spectrum --------
    function pickPlayer() {
        var ps = Mpris.players.values, best = null
        for (var i = 0; i < ps.length; i++) {
            if (ps[i].isPlaying) return ps[i]
            if (!best) best = ps[i]
        }
        return best
    }
    readonly property var player: pickPlayer()
    readonly property bool playing: player ? player.isPlaying : false
    property var bands: []
    readonly property real bass: bands.length > 3 ? (bands[0] + bands[1] + bands[2] + bands[3]) / 400 : 0
    Process {
        id: vizProc
        // the native helper if it was built/shipped, else the Python version
        command: ["sh", "-c", "if [ -x \"$0/xmb-viz\" ]; then exec \"$0/xmb-viz\"; else exec python3 -I \"$0/viz.py\"; fi", shell.xmbDir]
        running: shell.open && shell.playing
        stdout: SplitParser { onRead: data => shell.bands = data.split(" ").map(Number) }
        onRunningChanged: if (!running) shell.bands = []
    }
    Timer { running: shell.open && shell.playing; interval: 1000; repeat: true
            onTriggered: if (shell.player) shell.player.positionChanged() }
    function fmt(sec) { sec = Math.max(0, Math.floor(sec)); return Math.floor(sec / 60) + ":" + ("0" + (sec % 60)).slice(-2) }

    property var windowItems: []
    property bool freshOpen: false
    readonly property string xmbDir: Quickshell.shellDir

    // ---- what this system has (detect.sh) ---------------------------
    // Menu entries only appear when their tool is installed; Windows needs Hyprland.
    property var tools: ({})
    readonly property bool hypr: tools.compositor === "hyprland"
    // In the Steam Deck's distrobox container the menu has to start things on the host:
    // xmb-menu sets XMB_HOST_EXEC and everything the menu launches goes through distrobox-host-exec.
    readonly property var hostPrefix: Quickshell.env("XMB_HOST_EXEC") ? ["distrobox-host-exec"] : []
    function run(cmd) { Quickshell.execDetached(hostPrefix.concat(["sh", "-c", cmd])) }
    Process {
        id: detectProc
        command: shell.hostPrefix.concat(["sh", shell.xmbDir + "/detect.sh"])
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var t = {}
                text.split("\n").forEach(l => { var i = l.indexOf("="); if (i > 0) t[l.slice(0, i)] = l.slice(i + 1) })
                shell.tools = t
                shell.toolsLoaded = true
                shell.evaluatePlugins()
            }
        }
    }

    // ---- user entries: ~/.config/xmb/custom.json ----------------------
    // { "Media": [ { "label": "Jellyfin", "cmd": "jellyfin-tui" } ],
    //   "My Stuff": [ { "label": "Group", "children": [ { "label": "Foo", "cmd": "foo" } ] } ] }
    // A key that matches a category adds to it; any other key becomes a new category.
    property var custom: ({})
    readonly property string customPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/xmb/custom.json"
    FileView {
        path: shell.customPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { shell.custom = JSON.parse(text()) } catch (e) { shell.custom = {} } }
        onLoadFailed: shell.custom = {}
    }
    function customItems(name) {
        var x = custom[name]
        return Array.isArray(x) ? x.filter(i => i && i.label).map(i => ({ label: i.label, cmd: i.cmd || "", icon: i.icon || "", children: i.children })) : []
    }

    // ---- plugins (docs/PLUGIN_API.md) ---------------------------------
    readonly property string cfgDir: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/xmb"
    readonly property int apiVersion: 1
    property var pluginRecords: []           // every plugin found: { name, origin, dir, manifest, status, reason, settings }
    property string pluginSig: ""
    property var providerState: ({})         // plugin name -> { items, badge }
    property bool toolsLoaded: false
    property bool rawLoaded: false
    property string rawPlugins: ""
    property var pendingRecs: []
    property var availHost: []
    property var availLocal: []
    property int availWait: 0
    property int kick: 0                     // bump to re-run every provider now
    property var panel: ({ visible: false, title: "", text: "", busy: false })
    property var inputItem: null

    Process {
        id: pluginsProc
        command: shell.hostPrefix.concat(["env", "XMB_CORE=" + shell.xmbDir, "XMB_CONFIG_DIR=" + shell.cfgDir, "sh", shell.xmbDir + "/plugins.sh"])
        running: true
        stdout: StdioCollector { onStreamFinished: { shell.rawPlugins = text; shell.rawLoaded = true; shell.evaluatePlugins() } }
    }
    Timer { id: reloadTimer; interval: 600; onTriggered: if (!pluginsProc.running) pluginsProc.running = true }

    function parseEnv(text) {
        var m = {}
        text.split("\n").forEach(l => { var i = l.indexOf("="); if (i > 0) m[l.slice(0, i)] = l.slice(i + 1) })
        return m
    }
    function okColor(c) { return (typeof c === "string" && /^#[0-9a-fA-F]{6,8}$/.test(c)) ? c : "" }
    function cap(s) { return String(s).slice(0, 300) }

    // validate a provider/plugin manifest and decide its status; the command check follows asynchronously
    function evaluatePlugins() {
        if (!toolsLoaded || !rawLoaded || availWait > 0) return
        var lists = { enabled: [], disabled: [] }, recs = [], cur = null
        rawPlugins.split(/^@@/m).forEach(blk => {
            if (!blk.trim()) return
            var nl = blk.indexOf("\n")
            var head = blk.slice(0, nl < 0 ? blk.length : nl).split("\t"), body = nl < 0 ? "" : blk.slice(nl + 1)
            if (head[0] === "LIST") lists[head[1]] = body.split("\n").map(x => x.trim()).filter(x => x && x[0] !== "#")
            else if (head[0] === "PLUGIN") { cur = { origin: head[1], dir: head[2], name: head[2].split("/").pop(), body: body, settingsText: "" }; recs.push(cur) }
            else if (head[0] === "SETTINGS" && cur) cur.settingsText = body
        })
        var byName = {}
        var host = {}, local = {}
        recs.forEach(r => {
            r.status = "pending"; r.reason = ""
            try { r.manifest = JSON.parse(r.body) } catch (e) { r.status = "invalid"; r.reason = "manifest is not valid JSON"; r.manifest = {}; return }
            var m = r.manifest
            if (m.api !== apiVersion) { r.status = "invalid"; r.reason = "needs plugin API " + m.api + ", this menu supports " + apiVersion; return }
            if (!/^[a-z0-9-]+$/.test(r.name) || (m.name && m.name !== r.name)) { r.status = "invalid"; r.reason = "name must match the folder name ([a-z0-9-])"; return }
            if (!m.category || typeof m.category.name !== "string") { r.status = "invalid"; r.reason = "missing category.name"; return }
            if (m.provider && (!Array.isArray(m.provider.command) || m.provider.command.length === 0)) { r.status = "invalid"; r.reason = "provider.command must be a list"; return }
            // settings: manifest defaults overridden by the user's values
            r.settings = {}
            Object.keys(m.settings || {}).forEach(k => { if (/^[A-Za-z0-9_]+$/.test(k)) r.settings[k.toUpperCase()] = String((m.settings[k] || {}).default !== undefined ? m.settings[k].default : "") })
            var saved = parseEnv(r.settingsText)
            Object.keys(saved).forEach(k => { if (k in r.settings) r.settings[k] = saved[k] })
            var on = lists.disabled.indexOf(r.name) < 0 && (r.origin === "user" || m.enabledByDefault === true || lists.enabled.indexOf(r.name) >= 0)
            if (!on) { r.status = "off"; return }
            var comp = (m.requires && m.requires.compositor) || ["any"]
            if (comp.indexOf("any") < 0 && comp.indexOf(tools.compositor) < 0) { r.status = "unavailable"; r.reason = "needs " + comp.join("/"); return }
            var cmds = (m.requires && m.requires.commands) || []
            cmds.forEach(c => { if (/^[A-Za-z0-9._+-]+$/.test(c)) ((m.runs || "host") === "container" ? local : host)[c] = true })
        })
        // a user plugin replaces a shipped one of the same name
        recs.forEach(r => { byName[r.name] = r })
        pendingRecs = Object.keys(byName).sort().map(k => byName[k])
        var hl = Object.keys(host), ll = Object.keys(local)
        if (hostPrefix.length === 0) { ll = ll.concat(hl); hl = [] }
        availHost = []; availLocal = []
        availWait = (hl.length ? 1 : 0) + (ll.length ? 1 : 0)
        if (availWait === 0) { finalizePlugins(); return }
        var probe = ["sh", "-c", 'for c in "$@"; do command -v "$c" >/dev/null 2>&1 && echo "$c"; done', "avail"]
        if (hl.length) { availHostProc.command = hostPrefix.concat(probe, hl); availHostProc.running = true }
        if (ll.length) { availLocalProc.command = probe.concat(ll); availLocalProc.running = true }
    }
    Process { id: availHostProc
        stdout: StdioCollector { onStreamFinished: { shell.availHost = text.split("\n").filter(x => x); shell.availDone() } } }
    Process { id: availLocalProc
        stdout: StdioCollector { onStreamFinished: { shell.availLocal = text.split("\n").filter(x => x); shell.availDone() } } }
    function availDone() { availWait = Math.max(0, availWait - 1); if (availWait === 0) finalizePlugins() }

    function finalizePlugins() {
        pendingRecs.forEach(r => {
            if (r.status !== "pending") return
            var m = r.manifest, cmds = (m.requires && m.requires.commands) || [], inContainer = (m.runs || "host") === "container"
            var have = (inContainer || hostPrefix.length === 0) ? availLocal : availHost
            var missing = cmds.filter(c => have.indexOf(c) < 0)
            if (missing.length) { r.status = "unavailable"; r.reason = "needs " + missing.join(", ") }
            else r.status = "on"
        })
        var out = pendingRecs.map(r => ({ name: r.name, origin: r.origin, dir: r.dir, manifest: r.manifest, status: r.status, reason: r.reason, settings: r.settings || {} }))
        var sig = JSON.stringify(out)
        if (sig !== pluginSig) {
            out.forEach(r => { if (r.status !== "on" && r.status !== "off" && r.reason) console.warn("xmb plugin " + r.name + ": " + r.reason) })
            pluginSig = sig; pluginRecords = out
        }
    }

    // ---- plugin commands: always `env KEY=VAL ... cmd`, on the host unless runs says container -----
    function pluginEnv(p, extra) {
        var e = { XMB_API: String(apiVersion), XMB_PLUGIN_DIR: p ? p.dir : "", XMB_COMPOSITOR: tools.compositor || "",
                  XMB_CONFIG_DIR: cfgDir, XMB_CORE: xmbDir, XMB_TERMINAL: tools.terminal || "" }
        if (p) Object.keys(p.settings || {}).forEach(k => e["XMB_SETTING_" + k] = p.settings[k])
        if (extra) Object.keys(extra).forEach(k => e[k] = extra[k])
        return e
    }
    function wrap(argv, env, host) {
        return (host ? hostPrefix : []).concat(["env"], Object.keys(env).map(k => k + "=" + env[k]), argv)
    }
    function itemHost(it) { return ((it.runs || (it.plugin && it.plugin.manifest.runs) || "host")) !== "container" }
    function itemArgv(it) {
        if (it.argv) return it.argv
        return ["sh", "-c", (it.plugin ? 'cd "$XMB_PLUGIN_DIR" 2>/dev/null; ' : "") + it.cmd]
    }
    function providerCommand(r) {
        var pv = r.manifest.provider, host = (pv.runs || r.manifest.runs || "host") !== "container"
        return wrap(["sh", "-c", 'cd "$XMB_PLUGIN_DIR" && exec "$@"', "xmb-provider"].concat(pv.command.map(String)), pluginEnv(r), host)
    }

    // plugin / custom.json item -> what the renderer and activate() understand; text stays text
    function norm(it, p, depth) {
        if (!it || typeof it.label !== "string" || (depth || 0) > 4) return null
        var o = { label: cap(it.label), plugin: p || null, icon: typeof it.icon === "string" ? it.icon : "" }
        if (typeof it.sub === "string") o.sub = cap(it.sub)
        if (it.pill && typeof it.pill.text === "string") { o.pill = cap(it.pill.text); var pc = okColor(it.pill.color); if (pc) o.pillColor = pc }
        if (it.dot && okColor(it.dot.color)) { o.dot = it.dot.color; o.pulse = it.dot.pulse === true }
        if (typeof it.cmd === "string") o.cmd = it.cmd
        if (Array.isArray(it.children)) o.children = it.children.map(c => norm(c, p, (depth || 0) + 1)).filter(Boolean)
        if (it.close && typeof it.close.cmd === "string") o.close = { cmd: it.close.cmd }
        if (it.input && typeof it.input.prompt === "string") o.input = { prompt: cap(it.input.prompt) }
        if (["notify", "clipboard", "panel"].indexOf(it.output) >= 0) o.output = it.output
        if (it.runs === "host" || it.runs === "container") o.runs = it.runs
        return o
    }

    function providerResult(r, text) {
        try {
            var d = JSON.parse(text)
            var items = Array.isArray(d.items) ? d.items.slice(0, 200).map(i => norm(i, r)).filter(Boolean) : []
            var badge = null
            if (d.badge && Number(d.badge.count) > 0)
                badge = { count: Number(d.badge.count), color: okColor(d.badge.color) || "#3fd6ea", pulse: d.badge.pulse === true }
            var st = Object.assign({}, providerState); st[r.name] = { items: items, badge: badge }; providerState = st
        } catch (e) { console.warn("xmb plugin " + r.name + ": provider output ignored (" + e + ")") }
    }
    Instantiator {
        model: shell.pluginRecords.filter(r => r.status === "on" && r.manifest.provider)
        delegate: QtObject {
            id: pr
            required property var modelData
            readonly property var prov: modelData.manifest.provider
            property Process proc: Process {
                command: shell.providerCommand(pr.modelData)
                workingDirectory: pr.modelData.dir
                stdout: StdioCollector { onStreamFinished: shell.providerResult(pr.modelData, text) }
            }
            property Timer tick: Timer {
                interval: Math.max(1, Number(pr.prov.interval) || 3) * 1000
                repeat: true; running: shell.open; triggeredOnStart: true
                onTriggered: if (!pr.proc.running) pr.proc.running = true
            }
            property Timer killer: Timer {                    // a provider that hangs is stopped
                interval: Math.max(1, Number(pr.prov.timeout) || 5) * 1000
                running: pr.proc.running
                onTriggered: pr.proc.running = false
            }
            property Connections kicker: Connections {
                target: shell
                function onKickChanged() { if (!pr.proc.running) pr.proc.running = true }
            }
        }
    }

    // run an item (optionally with typed input); items with `output` capture stdout
    function execItem(it, input) {
        var env = pluginEnv(it.plugin, input !== undefined ? { XMB_INPUT: input } : null)
        var cmd = wrap(itemArgv(it), env, itemHost(it))
        if (!it.output) { Quickshell.execDetached(cmd); if (it.reload) reloadTimer.restart(); return }
        if (outProc.running) return
        outItem = it
        outExited = false; outFinished = false
        if (it.output === "panel") panel = { visible: true, title: it.label, text: "Working…", busy: true }
        outProc.command = cmd
        outProc.running = true
    }
    property var outItem: null
    property bool outExited: false
    property bool outFinished: false
    property int outCode: 0
    Process {
        id: outProc
        stdout: StdioCollector { id: outStd; onStreamFinished: { shell.outFinished = true; shell.maybeDeliver() } }
        stderr: StdioCollector { id: outErr }
        onExited: (code, status) => { shell.outCode = code; shell.outExited = true; shell.maybeDeliver() }
    }
    function maybeDeliver() {
        if (!outExited || !outFinished || !outItem) return
        var it = outItem; outItem = null
        var out = outStd.text.length ? outStd.text : outErr.text
        if (outCode !== 0) out = (out ? out + "\n\n" : "") + "(exit code " + outCode + ")"
        out = out.slice(0, 262144)
        if (it.output === "panel") panel = { visible: true, title: it.label, text: out || "(no output)", busy: false }
        else if (it.output === "clipboard") Quickshell.execDetached(hostPrefix.concat(["sh", "-c", 'printf %s "$1" | wl-copy', "xmb", outStd.text]))
        else Quickshell.execDetached(hostPrefix.concat(["notify-send", it.label, out.slice(0, 500)]))
        if (it.reload) reloadTimer.restart()
    }

    Process {
        id: gamesProc
        command: ["sh", shell.xmbDir + "/games.sh"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                shell.steamItems = text.split("\n").filter(l => l.length > 0).map(l => {
                    var p = l.split("\t")
                    return { label: p[1], cmd: (shell.tools.steam || "steam") + " steam://rungameid/" + p[0], icon: "steam_icon_" + p[0], iconFallback: "steam" }
                })
            }
        }
    }
    // open windows across every monitor/workspace, most recently used first
    Process {
        id: winProc
        command: shell.hostPrefix.concat(["sh", "-c", "hyprctl monitors -j; echo @@@; hyprctl clients -j"])
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var parts = text.split("@@@")
                    var mons = {}
                    JSON.parse(parts[0]).forEach(m => mons[m.id] = m.name)
                    var multi = Object.keys(mons).length > 1
                    var cl = JSON.parse(parts[1]).filter(c => c.mapped && c.class !== "xmb")
                    cl.sort((a, b) => a.focusHistoryID - b.focusHistoryID)
                    var out = cl.map(c => {
                        var ws = c.workspace.name.indexOf("special:") === 0 ? "Scratchpad" : "Workspace " + c.workspace.name
                        var entry = DesktopEntries.heuristicLookup(c.class)
                        return { label: c.title || c.class, sub: c.class, icon: (entry && entry.icon) ? entry.icon : c.class,
                                 pill: (multi ? (mons[c.monitor] || "") + " · " : "") + ws,
                                 pillColor: c.workspace.name.indexOf("special:") === 0 ? "#b794f0" : "#6fe6ff",
                                 close: { cmd: shell.hyprCmd("hl.dsp.window.close({ window = \"address:" + c.address + "\" })", "closewindow address:" + c.address) },
                                 cmd: shell.hyprCmd("hl.dsp.focus({ window = \"address:" + c.address + "\" })", "focuswindow address:" + c.address) }
                    })
                    shell.windowItems = out
                    if (shell.freshOpen) {            // alt-tab feel: start on the previous window
                        shell.freshOpen = false
                        var sl = root.sel.slice(); sl[0] = Math.min(1, Math.max(0, out.length - 1)); root.sel = sl
                    }
                } catch (e) {}
            }
        }
    }
    // Hyprland's Lua config (0.5x+) and classic configs take different dispatcher syntax
    function hyprCmd(lua, classic) {
        return "hyprctl dispatch " + (tools.hypr_lua === "1" ? "'" + lua + "'" : classic)
    }

    // refresh the window list when Hyprland says something changed, not on a timer
    Timer { id: winDebounce; interval: 120
            onTriggered: if (!winProc.running) winProc.running = true }
    Connections {
        target: Hyprland
        enabled: shell.open && shell.hypr
        function onRawEvent(ev) { winDebounce.restart() }
    }

    onOpenChanged: {
        if (open) { freshOpen = true; if (hypr) winProc.running = true; gamesProc.running = true; if (!pluginsProc.running) pluginsProc.running = true }
        else { root.stack = []; panel = { visible: false, title: "", text: "", busy: false }; inputItem = null }
    }

    function sh(label, cmd, icon) { return { label: label, cmd: cmd, icon: icon || "" } }
    // a menu entry only when its tool exists on this system
    function opt(label, cmd) { return cmd ? [sh(label, cmd)] : [] }

    function buildCategories() {
        var fm = tools.filemanager || ""
        var cats = []
        if (hypr) cats.push({ name: "Windows", glyph: String.fromCodePoint(0xF05B2), items: windowItems })
        cats.push({ name: "Apps",  glyph: "󰀻", items: appItems })
        cats.push({ name: "Games", glyph: String.fromCodePoint(0xF0297), items: gameItems })
        if (fm) cats.push({ name: "Files", glyph: "󰉋", items: [
            sh("Home",      fm + " ~"),
            sh("Downloads", fm + " ~/Downloads"),
            sh("Pictures",  fm + " ~/Pictures"),
            sh("Documents", fm + " ~/Documents") ] })
        cats.push({ name: "Media", glyph: "󰎆", items: [
            { label: player && player.isPlaying ? "Pause" : "Play", act: "toggle" },
            { label: "Next Track",     act: "next" },
            { label: "Previous Track", act: "prev" } ]
            .concat(opt("Volume Mixer", tools.mixer), opt("Screenshot", tools.screenshot)) })
        var conn = [].concat(opt("Network", tools.network), opt("Bluetooth", tools.bluetooth))
        if (conn.length > 0) cats.push({ name: "Settings", glyph: "󰒓", items: [ { label: "Connections", children: conn } ] })
        cats.push({ name: "Power", glyph: "󰐥", items: [].concat(
            opt("Lock", tools.lock),
            [sh("Suspend", "systemctl suspend")],
            opt("Log Out", tools.logout),
            [sh("Restart", "systemctl reboot"), sh("Shut Down", "systemctl poweroff")]) })

        // plugins: add to a matching category or create one at its position
        pluginRecords.filter(r => r.status === "on").forEach(r => {
            var c = r.manifest.category, st = providerState[r.name]
            var items = (Array.isArray(r.manifest.items) ? r.manifest.items.map(i => norm(i, r)).filter(Boolean) : []).concat(st ? st.items : [])
            var badge = st ? st.badge : null
            var tgt = cats.find(x => x.name === c.name)
            if (tgt) { tgt.items = tgt.items.concat(items); mergeBadge(tgt, badge) }
            else { var nc = { name: c.name, glyph: typeof c.glyph === "string" && c.glyph ? c.glyph : "󰐕", items: items, badge: null }; mergeBadge(nc, badge); placeCategory(cats, nc, c.position) }
        })
        if (pluginRecords.length > 0) {
            var sc = cats.find(x => x.name === "Settings")
            var entry = { label: "Plugins", children: pluginManagerItems() }
            if (sc) sc.items = sc.items.concat([entry])
            else placeCategory(cats, { name: "Settings", glyph: "󰒓", items: [entry] }, null)
        }

        // user entries: add to a matching category, or make a new one
        var known = {}
        cats.forEach(c => { known[c.name] = true; c.items = c.items.concat(customItems(c.name)) })
        Object.keys(custom).forEach(k => {
            if (!known[k] && customItems(k).length > 0)
                cats.splice(cats.length - 1, 0, { name: k, glyph: "󰐕", items: customItems(k) })   // before Power
        })
        return cats
    }
    property var categories: buildCategories()

    function mergeBadge(cat, b) {
        if (!b) return
        cat.badge = cat.badge ? { count: cat.badge.count + b.count, color: cat.badge.color, pulse: cat.badge.pulse || b.pulse } : b
    }
    // default: just before Power; before:X / after:X relative to X; the end if X is missing
    function placeCategory(cats, cat, position) {
        var pi = cats.findIndex(c => c.name === "Power")
        var at = pi < 0 ? cats.length : pi
        var m = /^(before|after):(.+)$/.exec(position || "")
        if (m) { var i = cats.findIndex(c => c.name === m[2]); at = i < 0 ? cats.length : (m[1] === "before" ? i : i + 1) }
        cats.splice(at, 0, cat)
    }

    // Settings > Plugins: enable/disable each plugin and edit its settings (written by setting.sh)
    function setArgv(r, key, val) { return ["sh", xmbDir + "/setting.sh", r.name, key, val] }
    function settingItem(r, key, spec) {
        var K = key.toUpperCase(), v = r.settings[K], label = (spec && spec.label) || key
        if (spec && spec.type === "choice" && Array.isArray(spec.choices))
            return { label: label, sub: v, children: spec.choices.map(c => {
                var o = { label: String(c), argv: setArgv(r, K, String(c)), reload: true }
                if (String(c) === v) o.pill = "current"
                return o }) }
        if (spec && spec.type === "bool")
            return { label: label, pill: v === "true" ? "on" : "off", argv: setArgv(r, K, v === "true" ? "false" : "true"), reload: true }
        return { label: label, sub: v || "(not set)", input: { prompt: label }, argv: setArgv(r, K, "-"), reload: true }
    }
    function pluginManagerItems() {
        return pluginRecords.map(r => {
            var m = r.manifest, kids = [], on = r.status === "on"
            if (r.status === "on" || r.status === "off")
                kids.push({ label: on ? "Disable" : "Enable", argv: ["sh", xmbDir + "/plugin-toggle.sh", r.name, on ? "off" : "on"], reload: true })
            else kids.push({ label: "Not available", sub: r.reason })
            if (on) Object.keys(m.settings || {}).forEach(k => { if (/^[A-Za-z0-9_]+$/.test(k)) kids.push(settingItem(r, k, m.settings[k])) })
            var o = { label: cap(m.title || r.name), sub: r.origin === "shipped" ? "included" : "yours", children: kids }
            o.pill = on ? "on" : (r.status === "off" ? "off" : "n/a")
            o.pillColor = on ? "#7dffb0" : "#99d8f4ff"
            return o
        })
    }

    // ---- window (follows the focused monitor) -----------------------
    PanelWindow {
        id: win
        visible: shell.open
        screen: {
            var n = (shell.hypr && Hyprland.focusedMonitor) ? Hyprland.focusedMonitor.name : ""
            for (var i = 0; i < Quickshell.screens.length; i++)
                if (Quickshell.screens[i].name === n) return Quickshell.screens[i]
            return Quickshell.screens[0]
        }
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "xmb"

        Item {
            id: root
            anchors.fill: parent
            focus: true

            property int cat: 0
            property var stack: []                       // open sub-menus: { title, items, saved }
            readonly property var currentItems: stack.length > 0 ? stack[stack.length - 1].items : (shell.categories[cat] ? shell.categories[cat].items : [])
            onCatChanged: stack = []
            function setSel(n) { var s2 = sel.slice(); s2[cat] = n; sel = s2 }
            function enter(it) {
                var st = stack.slice(); st.push({ title: it.label, items: it.children, saved: sel[cat] })
                stack = st; setSel(0)
            }
            function back() {
                if (stack.length === 0) return false
                var st = stack.slice(), top = st.pop(); stack = st; setSel(top.saved)
                return true
            }
            property var sel: new Array(32).fill(0)              // remembered item per category
            readonly property real rowY: height * 0.36
            readonly property real catW: 150
            readonly property real anchorX: width * 0.22
            readonly property color ink: "#d8f4ff"
            readonly property color aqua: "#3fd6ea"

            function mediaAct(a) {
                var p = shell.player
                if (!p) return
                if (a === "toggle") p.togglePlaying()
                else if (a === "next") p.next()
                else if (a === "prev") p.previous()
            }
            function activate() {
                var it = currentItems[sel[cat]]
                if (!it) return
                if (it.children) { enter(it); return }
                if (it.act) { mediaAct(it.act); return }
                if (it.input) { shell.inputItem = it; return }            // ask for a line of text first
                if (!it.entry && !it.cmd && !it.argv) return              // a label with nothing to run
                if (it.output !== "panel") shell.open = false             // the answer panel lives inside the menu
                if (it.entry && shell.hostPrefix.length === 0) it.entry.execute()
                else if (it.entry) Quickshell.execDetached({ command: shell.hostPrefix.concat(it.entry.command),
                                                             workingDirectory: it.entry.workingDirectory })
                else shell.execItem(it)
            }
            function submitInput(text) {
                var it = shell.inputItem
                if (!it) return
                shell.inputItem = null
                if (it.output !== "panel") shell.open = false
                shell.execItem(it, text)
            }
            property string pending: ""
            Timer { id: pendTimer; interval: 3000; onTriggered: root.pending = "" }
            Timer { id: refreshTimer; interval: 800
                    onTriggered: { if (shell.hypr) winProc.running = true; shell.kick++ } }
            function closeKey(it) { return (it && it.close) ? it.close.cmd : "" }
            // Delete: first press arms the row, second press (within 3s) closes it
            function closeItem() {
                var it = currentItems[sel[cat]]
                var key = closeKey(it)
                if (key === "") return
                if (pending !== key) { pending = key; pendTimer.restart(); return }
                pending = ""
                shell.execItem({ cmd: it.close.cmd, plugin: it.plugin, runs: it.runs })
                var s2 = sel.slice(); s2[cat] = Math.max(0, s2[cat] - 1); sel = s2
                refreshTimer.restart()
            }
            function moveItem(d) {
                var n = currentItems.length
                if (n === 0) return
                var s = sel.slice(); s[cat] = Math.max(0, Math.min(n - 1, s[cat] + d)); sel = s
            }
            Keys.onPressed: (e) => {
                if (shell.inputItem) { e.accepted = true; return }          // the text field handles its own keys
                if (shell.panel.visible) {
                    var page = panelFlick.height * 0.85, maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
                    var dy = 0
                    switch (e.key) {
                    case Qt.Key_Escape: case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Backspace: case Qt.Key_Q:
                        shell.panel = { visible: false, title: "", text: "", busy: false }; break
                    case Qt.Key_Up: case Qt.Key_K: dy = -60; break
                    case Qt.Key_Down: case Qt.Key_J: dy = 60; break
                    case Qt.Key_PageUp: dy = -page; break
                    case Qt.Key_PageDown: case Qt.Key_Space: dy = page; break
                    case Qt.Key_Home: panelFlick.contentY = 0; break
                    case Qt.Key_End: panelFlick.contentY = maxY; break
                    }
                    if (dy !== 0) panelFlick.contentY = Math.max(0, Math.min(maxY, panelFlick.contentY + dy))
                    e.accepted = true
                    return
                }
                switch (e.key) {
                case Qt.Key_Escape: if (!back()) shell.open = false; break
                case Qt.Key_Backspace: back(); break
                case Qt.Key_Left: case Qt.Key_A: case Qt.Key_H: if (!back()) cat = Math.max(0, cat - 1); break
                case Qt.Key_Right: case Qt.Key_D: case Qt.Key_L: cat = Math.min(shell.categories.length - 1, cat + 1); break
                case Qt.Key_Up: case Qt.Key_W: case Qt.Key_K: moveItem(-1); break
                case Qt.Key_Down: case Qt.Key_S: case Qt.Key_J: moveItem(1); break
                case Qt.Key_Delete: closeItem(); break
                case Qt.Key_P: mediaAct("toggle"); break
                case Qt.Key_N: mediaAct("next"); break
                case Qt.Key_B: mediaAct("prev"); break
                case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: activate(); break
                }
                e.accepted = true
            }

            // click outside closes
            MouseArea { anchors.fill: parent; onClicked: shell.open = false }

            // ---- deep-ocean backdrop with drifting waves ----
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#f4086a9c" }
                    GradientStop { position: 0.6; color: "#f804284a" }
                    GradientStop { position: 1.0; color: "#fa010c1e" }
                }
            }
            // drifting waves, drawn on the GPU (waves.frag); t advances 0.6/s while the menu is open
            ShaderEffect {
                id: waves
                anchors.fill: parent
                property size size: Qt.size(width, height)
                property real t: 0
                property real bass: shell.bass
                fragmentShader: Qt.resolvedUrl("waves.frag.qsb")
                NumberAnimation on t { from: 0; to: 3600; duration: 6000000; loops: Animation.Infinite; running: shell.open }
            }

            // thin horizontal highlight line through the crossbar
            Rectangle {
                y: root.rowY; width: parent.width; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.2; color: "#553fd6ea" }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            // clock, top right
            Text {
                anchors { top: parent.top; right: parent.right; margins: 40 }
                color: root.ink; font.family: "Noto Sans"; font.pixelSize: 26
                text: Qt.formatDateTime(clock.date, "ddd d MMM  hh:mm")
                SystemClock { id: clock; precision: SystemClock.Minutes }
            }

            // ---- the crossbar ----
            Repeater {
                model: shell.categories.length
                delegate: Item {
                    id: col
                    required property int index
                    readonly property bool isSel: index === root.cat
                    readonly property var cdata: shell.categories[index]
                    x: root.anchorX + (index - root.cat) * root.catW - root.catW / 2
                    width: root.catW; height: parent.height
                    Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

                    // category icon + name
                    Item {
                        y: root.rowY - 40; width: parent.width; height: 100
                        scale: col.isSel ? 1.0 : 0.72
                        opacity: col.isSel ? 1.0 : 0.55
                        Behavior on scale { NumberAnimation { duration: 220 } }
                        Behavior on opacity { NumberAnimation { duration: 220 } }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: col.cdata.glyph; color: col.isSel ? root.aqua : root.ink
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 64
                            style: Text.Outline; styleColor: "#6600c8ff"
                        }
                        Rectangle {
                            visible: col.cdata.badge !== undefined && col.cdata.badge !== null && col.cdata.badge.count > 0
                            x: parent.width / 2 + 16; y: 2; width: 24; height: 24; radius: 12
                            color: col.cdata.badge ? col.cdata.badge.color : "transparent"
                            border.color: "#ffffff"; border.width: 2
                            SequentialAnimation on opacity { running: !!(parent.visible && col.cdata.badge && col.cdata.badge.pulse); loops: Animation.Infinite
                                NumberAnimation { to: 0.55; duration: 700; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0;  duration: 700; easing.type: Easing.InOutSine } }
                            Text { anchors.centerIn: parent; color: "#04182c"; font.bold: true; font.pixelSize: 14
                                   font.family: "Noto Sans"; text: col.cdata.badge ? col.cdata.badge.count : "" }
                        }
                        Text {
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                            text: col.cdata.name; color: root.ink
                            font.family: "Noto Sans"; font.pixelSize: 15
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.cat = col.index }
                    }

                    // breadcrumb while inside a sub-menu
                    Text {
                        visible: col.isSel && root.stack.length > 0
                        x: root.catW / 2 + 4; y: root.rowY + 78
                        color: root.aqua; font.family: "Noto Sans"; font.pixelSize: 14
                        text: col.cdata.name + root.stack.map(e => "  ›  " + e.title).join("")
                    }
                    // vertical item list (selected category only)
                    Repeater {
                        model: col.isSel ? root.currentItems : []
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool armed: root.pending !== "" && root.pending === root.closeKey(modelData)
                            readonly property int cur: root.sel[root.cat]
                            readonly property int d: index - cur
                            x: 0; width: 520; height: 56
                            y: root.rowY + 120 + d * 64 - (d < 0 ? 170 : 0)
                            opacity: Math.abs(d) > 4 ? 0 : (d === 0 ? 1.0 : (d < 0 ? 0.35 : 0.65))
                            Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 220 } }

                            // glass pill behind the selected item
                            Rectangle {
                                visible: row.d === 0
                                x: root.catW / 2 - 14; width: parent.width - root.catW / 2 + 14
                                height: parent.height; radius: 14
                                border.color: "#88b8f4ff"; border.width: 1
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#552fb4f0" }
                                    GradientStop { position: 0.5; color: "#331d8fd0" }
                                    GradientStop { position: 0.51; color: "#2a0f6fb0" }
                                    GradientStop { position: 1.0; color: "#442aa0e0" }
                                }
                            }
                            Image {
                                x: root.catW / 2; anchors.verticalCenter: parent.verticalCenter
                                width: 36; height: 36; sourceSize: Qt.size(36, 36)
                                visible: status === Image.Ready
                                source: row.modelData.icon ? (Quickshell.iconPath(row.modelData.icon, true) || (row.modelData.iconFallback ? Quickshell.iconPath(row.modelData.iconFallback, true) : "")) : ""
                            }
                            // status orb for agents
                            Rectangle {
                                visible: row.modelData.dot !== undefined
                                x: root.catW / 2 + 6; anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20; radius: 10
                                color: row.modelData.dot || "transparent"
                                border.color: "#ccffffff"; border.width: 2
                                SequentialAnimation on scale { running: row.modelData.pulse === true; loops: Animation.Infinite
                                    NumberAnimation { to: 1.25; duration: 650; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 0.9;  duration: 650; easing.type: Easing.InOutSine } }
                            }
                            Text {
                                visible: row.modelData.children !== undefined
                                anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                                text: "›"; color: root.ink; font.pixelSize: 28; font.family: "Noto Sans"
                            }
                            // status pill on the right
                            Rectangle {
                                visible: row.modelData.pill !== undefined
                                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                                id: pillBox; height: 26; width: pillText.implicitWidth + 24; radius: 13
                                color: "#33000000"; border.width: 1; border.color: row.armed ? "#ff6a5a" : (row.modelData.dot || row.modelData.pillColor || "transparent")
                                Text { id: pillText; anchors.centerIn: parent; text: row.armed ? "Press Del again" : (row.modelData.pill || "")
                                       color: row.armed ? "#ff6a5a" : (row.modelData.dot || row.modelData.pillColor || root.ink); font.pixelSize: 13; font.bold: true
                                       font.family: "Noto Sans" }
                            }
                            Text {
                                x: root.catW / 2 + 50; anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: row.modelData.sub ? -8 : 0
                                width: parent.width - root.catW / 2 - 64 - (row.modelData.pill ? pillBox.width + 24 : 0); elide: Text.ElideRight
                                text: row.modelData.label; color: root.ink
                                font.family: "Noto Sans"; font.pixelSize: row.d === 0 ? 22 : 19
                                font.bold: row.d === 0
                            }
                            Text {
                                visible: row.modelData.sub !== undefined
                                x: root.catW / 2 + 50; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 14
                                text: row.modelData.sub || ""; color: "#99d8f4ff"; font.pixelSize: 12; font.family: "Noto Sans"
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { var s = root.sel.slice(); s[root.cat] = row.index; root.sel = s
                                             if (row.d === 0) root.activate() }
                            }
                        }
                    }
                }
            }


            // ---- now playing card (Media category) ----
            Item {
                id: card
                readonly property bool active: root.cat === shell.categories.findIndex(c => c.name === "Media")
                visible: opacity > 0.01
                opacity: active ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 260 } }
                x: root.width - 760; y: root.rowY + 70; width: 700; height: 420

                Rectangle {
                    anchors.fill: parent; radius: 18
                    border.color: "#66b8f4ff"; border.width: 1
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#4d2fb4f0" }
                        GradientStop { position: 0.45; color: "#2a1d8fd0" }
                        GradientStop { position: 0.46; color: "#220f6fb0" }
                        GradientStop { position: 1.0; color: "#3d04284a" }
                    }
                }
                // album art in a glossy frame
                Rectangle {
                    id: artFrame
                    x: 24; y: 24; width: 240; height: 240; radius: 10
                    color: "#33000000"; border.color: "#ccffffff"; border.width: 2
                    Image {
                        anchors { fill: parent; margins: 3 }
                        fillMode: Image.PreserveAspectCrop; asynchronous: true
                        sourceSize: Qt.size(480, 480)
                        source: shell.player && shell.player.trackArtUrl ? shell.player.trackArtUrl : ""
                    }
                    Text { anchors.centerIn: parent; visible: !shell.player || !shell.player.trackArtUrl
                           text: String.fromCodePoint(0xF0025); color: "#667fb8d6"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 90 }
                    Rectangle {  // gloss
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 3 }
                        height: parent.height / 2 - 3; radius: 8
                        gradient: Gradient { GradientStop { position: 0.0; color: "#40ffffff" } GradientStop { position: 1.0; color: "#05ffffff" } }
                    }
                }
                // details
                Column {
                    x: 288; y: 28; width: parent.width - 288 - 24; spacing: 6
                    Text { width: parent.width; elide: Text.ElideRight; color: root.ink; font.family: "Noto Sans"
                           font.pixelSize: 26; font.bold: true
                           text: shell.player ? (shell.player.trackTitle || "Unknown title") : "Nothing playing" }
                    Text { width: parent.width; elide: Text.ElideRight; color: root.aqua; font.family: "Noto Sans"; font.pixelSize: 18
                           text: shell.player ? (shell.player.trackArtist || "") : "Play something in a media player to start" }
                    Text { width: parent.width; elide: Text.ElideRight; color: "#b8dcee"; font.family: "Noto Sans"; font.pixelSize: 15
                           text: shell.player ? (shell.player.trackAlbum || "") : "" }
                    Text { color: "#7fb8d6"; font.family: "Noto Sans"; font.pixelSize: 13
                           text: shell.player ? ((shell.player.isPlaying ? "▶ Playing" : "❚❚ Paused") + "  ·  " + (shell.player.identity || "")) : "" }
                }
                // progress
                Item {
                    x: 288; y: 196; width: parent.width - 288 - 24; height: 40
                    visible: !!shell.player && shell.player.length > 0
                    Rectangle { y: 8; width: parent.width; height: 6; radius: 3; color: "#33ffffff"
                        Rectangle { height: parent.height; radius: 3; color: root.aqua
                                    width: shell.player && shell.player.length > 0 ? parent.width * Math.min(1, shell.player.position / shell.player.length) : 0 } }
                    Text { y: 20; color: "#b8dcee"; font.pixelSize: 12; font.family: "Noto Sans"; text: shell.player ? shell.fmt(shell.player.position) : "" }
                    Text { y: 20; anchors.right: parent.right; color: "#b8dcee"; font.pixelSize: 12; font.family: "Noto Sans"; text: shell.player ? shell.fmt(shell.player.length) : "" }
                }
                // spectrum
                Canvas {
                    id: spec
                    x: 24; y: 284; width: parent.width - 48; height: 112
                    property var b: shell.bands
                    onBChanged: requestPaint()
                    onPaint: {
                        var c = getContext("2d"); c.clearRect(0, 0, width, height)
                        var n = 32, gap = 4, bw = (width - gap * (n - 1)) / n
                        for (var i = 0; i < n; i++) {
                            var v = (b && b.length > i) ? b[i] / 100 : 0
                            var h = Math.max(3, v * height), x = i * (bw + gap)
                            var g = c.createLinearGradient(0, height - h, 0, height)
                            g.addColorStop(0, "rgba(220,250,255,0.95)"); g.addColorStop(0.5, "rgba(63,214,234,0.85)"); g.addColorStop(1, "rgba(29,143,208,0.55)")
                            c.fillStyle = g
                            c.fillRect(x, height - h, bw, h)
                        }
                    }
                }
            }

            // one line of text for items with `input`
            Rectangle {
                visible: shell.inputItem !== null
                anchors.centerIn: parent; width: Math.min(parent.width - 120, 900); height: 124; radius: 16
                color: "#f0052a45"; border.color: "#66b8f4ff"; border.width: 1
                Column {
                    anchors.fill: parent; anchors.margins: 24; spacing: 14
                    Text { text: shell.inputItem ? shell.inputItem.input.prompt : ""; color: root.aqua
                           font.family: "Noto Sans"; font.pixelSize: 16; elide: Text.ElideRight; width: parent.width }
                    TextInput {
                        id: inputField
                        width: parent.width; clip: true
                        color: root.ink; font.family: "Noto Sans"; font.pixelSize: 24
                        onVisibleChanged: { if (visible) { text = ""; forceActiveFocus() } else root.forceActiveFocus() }
                        Keys.onPressed: (e) => {
                            if (e.key === Qt.Key_Escape) { shell.inputItem = null; e.accepted = true }
                            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { root.submitInput(text); e.accepted = true }
                        }
                    }
                }
            }
            // a command's answer, as plain text (never interpreted as markup)
            Rectangle {
                visible: shell.panel.visible
                anchors.centerIn: parent; width: parent.width * 0.72; height: parent.height * 0.7; radius: 18
                color: "#f5052a45"; border.color: "#66b8f4ff"; border.width: 1
                Text {
                    x: 28; y: 20; width: parent.width - 56; elide: Text.ElideRight
                    text: shell.panel.title + (shell.panel.busy ? "  …" : "")
                    color: root.aqua; font.family: "Noto Sans"; font.pixelSize: 18
                }
                Flickable {
                    id: panelFlick
                    x: 28; y: 64; width: parent.width - 56; height: parent.height - 64 - 48
                    contentWidth: width; contentHeight: panelBody.paintedHeight; clip: true
                    onVisibleChanged: if (visible) contentY = 0
                    Text {
                        id: panelBody
                        width: panelFlick.width; text: shell.panel.text
                        textFormat: Text.PlainText; wrapMode: Text.Wrap
                        color: root.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 17
                    }
                }
                Text {
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 16 }
                    text: "↑/↓  PgUp/PgDn  scroll        Esc  close"
                    color: "#99d8f4ff"; font.family: "Noto Sans"; font.pixelSize: 13
                }
            }

            // key hints
            Text {
                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 28 }
                color: "#99d8f4ff"; font.family: "Noto Sans"; font.pixelSize: 14
                text: "←/→ category    ↑/↓ item    Enter open/select    ← back    P play/pause  N next  B prev    Del close / stop    Esc close"
            }
        }
    }
}
