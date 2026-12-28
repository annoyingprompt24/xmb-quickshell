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
                                 pillColor: c.workspace.name.indexOf("special:") === 0 ? "#b794f0" : "#6fe6ff", closeAddr: c.address,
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
        if (open) { freshOpen = true; if (hypr) winProc.running = true; gamesProc.running = true }
        else root.stack = []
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
            readonly property var currentItems: stack.length > 0 ? stack[stack.length - 1].items : shell.categories[cat].items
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
                shell.open = false
                if (it.entry && shell.hostPrefix.length === 0) it.entry.execute()
                else if (it.entry) Quickshell.execDetached({ command: shell.hostPrefix.concat(it.entry.command),
                                                             workingDirectory: it.entry.workingDirectory })
                else shell.run(it.cmd)
            }
            property string pending: ""
            Timer { id: pendTimer; interval: 3000; onTriggered: root.pending = "" }
            Timer { id: refreshTimer; interval: 800
                    onTriggered: if (shell.hypr) winProc.running = true }
            function closeKey(it) { return it ? (it.closeAddr || "") : "" }
            // Delete: first press arms the row, second press (within 3s) closes it
            function closeItem() {
                var it = currentItems[sel[cat]]
                var key = closeKey(it)
                if (key === "") return
                if (pending !== key) { pending = key; pendTimer.restart(); return }
                pending = ""
                shell.run(shell.hyprCmd("hl.dsp.window.close({ window = \"address:" + it.closeAddr + "\" })", "closewindow address:" + it.closeAddr))
                var s2 = sel.slice(); s2[cat] = Math.max(0, s2[cat] - 1); sel = s2
                refreshTimer.restart()
            }
            function moveItem(d) {
                var n = currentItems.length
                if (n === 0) return
                var s = sel.slice(); s[cat] = Math.max(0, Math.min(n - 1, s[cat] + d)); sel = s
            }
            Keys.onPressed: (e) => {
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

            // key hints
            Text {
                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 28 }
                color: "#99d8f4ff"; font.family: "Noto Sans"; font.pixelSize: 14
                text: "←/→ category    ↑/↓ item    Enter open/select    ← back    P play/pause  N next  B prev    Del close / stop    Esc close"
            }
        }
    }
}
