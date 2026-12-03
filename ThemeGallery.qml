import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Omarchy overlay plugin entry point for Theme Gallery.
//
// Summon via the shell:
//   omarchy-shell shell summon jstxn.theme-gallery '{}'
// or via this plugin's IPC target:
//   omarchy-shell jstxn.theme-gallery toggle
Item {
    id: root

    property var shell: null
    property var manifest: null

    property bool opened: false
    readonly property string pluginId: (manifest && manifest.id) || "jstxn.theme-gallery"
    readonly property string home: Quickshell.env("HOME")
    readonly property string helperPath: localPath("scripts/gallery-helper.py")

    readonly property color surfaceColor: Commons.Color.menu.background
    readonly property color foregroundColor: Commons.Color.menu.text
    readonly property color accentColor: Commons.Color.accent
    readonly property color scrimColor: Commons.Color.menu.scrim
    readonly property color borderColor: Commons.Color.menu.border
    readonly property var borderSpec: Border.surfaceSpec("menu", "border", borderColor, Math.max(1, Style.space(1)))
    readonly property int cornerRadius: Style.cornerRadius
    readonly property string fontFamily: Style.font.menuFamily || "monospace"

    // Derive a slightly recessed background for inputs and the preview frame
    // that works on both dark and light Omarchy themes.
    readonly property color recessedColor: {
        const bg = surfaceColor
        const luminance = 0.2126 * bg.r + 0.7152 * bg.g + 0.0722 * bg.b
        const factor = luminance < 0.5 ? 0.76 : 0.94
        return Qt.rgba(bg.r * factor, bg.g * factor, bg.b * factor, bg.a)
    }

    function localPath(relativePath) {
        const url = Qt.resolvedUrl(relativePath).toString()
        if (url.indexOf("file://") === 0)
            return decodeURIComponent(url.slice(7))
        return url
    }

    function fileUrl(path) {
        const raw = String(path || "")
        if (!raw)
            return ""
        return "file://" + raw.split("/").map(encodeURIComponent).join("/")
    }

    function open(payloadJson) {
        var options = null
        if (payloadJson) {
            try {
                const parsed = JSON.parse(String(payloadJson))
                if (parsed && typeof parsed === "object")
                    options = parsed
            } catch (e) {
                // Ignore malformed caller payloads and open with defaults.
            }
        }
        root.opened = true
        galleryView.prepareForOpen(options)
        backend.scan()
        backend.reload()
        updateCheckProcess.run(["update-check"])
        Qt.callLater(function() { galleryView.focusList() })
    }

    function close() {
        galleryView.closePopup()
        root.opened = false
    }

    // Always allowed: a running apply keeps going in the background and reports in the status line.
    function dismiss() {
        galleryView.closePopup()
        root.opened = false
        if (root.shell && typeof root.shell.hide === "function")
            root.shell.hide(root.pluginId)
    }

    IpcHandler {
        target: "jstxn.theme-gallery"

        function open(): string {
            if (root.shell && typeof root.shell.summon === "function")
                return root.shell.summon(root.pluginId, "{}") ? "ok" : "error"
            root.open("{}")
            return "ok"
        }

        function close(): string {
            root.dismiss()
            return "ok"
        }

        function toggle(): string {
            if (root.opened) {
                root.dismiss()
                return "ok"
            }
            if (root.shell && typeof root.shell.summon === "function")
                return root.shell.summon(root.pluginId, "{}") ? "ok" : "error"
            root.open("{}")
            return "ok"
        }

        // Switch to the saved light or dark mode theme, or flip between them.
        function mode(name: string): string {
            if (name !== "light" && name !== "dark" && name !== "toggle")
                return "usage: mode light|dark|toggle"
            return backend.switchMode(name) ? "ok" : "busy"
        }
    }

    // Track external theme switches so the active badge stays accurate while keepLoaded is true.
    FileView {
        id: activeThemeFile
        path: root.home + "/.local/state/omarchy/current/theme.name"
        watchChanges: true
        onLoaded: backend.updateActive(text())
        onFileChanged: reload()
    }

    // Runs scripts/gallery-helper.py and waits for both process exit and collected
    // stream EOF before emitting completed(), avoiding pipe-drain races and stale text.
    component HelperProcess: Process {
        id: hp
        property bool collectStdout: true
        property bool collectStderr: false
        property bool _active: false
        property bool _exited: false
        property bool _outDone: true
        property bool _errDone: true
        property int _exitCode: -1
        property string _outText: ""
        property string _errText: ""

        signal completed(int exitCode, string stdoutText, string stderrText)

        function cancel() {
            _active = false
            running = false
        }

        function run(args) {
            _active = false
            running = false
            _exited = false
            _exitCode = -1
            _outDone = !collectStdout
            _errDone = !collectStderr
            _outText = ""
            _errText = ""
            _active = true
            command = ["/usr/bin/python3", "-B", root.helperPath].concat(args)
            running = true
        }

        function _maybeFinish() {
            if (!_active || !_exited || !_outDone || !_errDone)
                return
            _active = false
            completed(_exitCode, _outText, _errText)
        }

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (!hp._active || !hp.collectStdout)
                    return
                hp._outText = text
                hp._outDone = true
                hp._maybeFinish()
            }
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (!hp._active || !hp.collectStderr)
                    return
                hp._errText = text
                hp._errDone = true
                hp._maybeFinish()
            }
        }
        onExited: function(exitCode) {
            if (!_active)
                return
            _exitCode = exitCode
            _exited = true
            _maybeFinish()
        }
    }

    QtObject {
        id: backend

        property var entries: []
        property var favorites: []
        property var modes: ({})
        property bool modesDirty: false
        property bool savingModes: false
        property url preview: ""
        property bool previewLoading: false
        property string status: ""
        property bool busy: false
        property bool refreshing: false
        property string active: ""
        property var themePalettes: ({})
        property bool paletteLoading: false
        property bool updateAvailable: false

        property int snapshotGen: 0
        property int appliedSnapshotGen: 0
        property bool scanPending: false
        property int previewRequest: 0
        property string pendingPreviewUrl: ""
        property string pendingPreviewKey: ""
        property var cachedPreviewPaths: ({})
        property var checkedPalettes: ({})
        property string actionName: ""
        property var pendingFavoriteSlugs: []
        property var pendingPaletteUpdates: ({})
        property bool bulkPaletteRequested: false

        signal listAboutToChange(bool colorsOnly)
        signal listChanged(bool colorsOnly)

        function updateActive(raw) {
            const next = String(raw || "").trim()
            if (next && next !== active)
                active = next
        }

        function applySnapshot(snapshot, gen) {
            if (!snapshot || typeof snapshot !== "object" || gen < appliedSnapshotGen)
                return
            appliedSnapshotGen = gen
            listAboutToChange(false)
            if (typeof snapshot.active === "string")
                active = snapshot.active
            if (Array.isArray(snapshot.entries)) {
                entries = snapshot.entries
                var checked = ({})
                for (var key in checkedPalettes)
                    checked[key] = checkedPalettes[key]
                for (var i = 0; i < snapshot.entries.length; i++) {
                    const row = snapshot.entries[i]
                    if (row && row.paletteChecked)
                        checked[row.key] = true
                }
                checkedPalettes = checked
            }
            if (snapshot.themePalettes && typeof snapshot.themePalettes === "object")
                themePalettes = snapshot.themePalettes
            if (Array.isArray(snapshot.favorites) && !favoriteProcess.running && !pendingFavoriteSlugs.length)
                favorites = snapshot.favorites
            if (snapshot.modes && typeof snapshot.modes === "object" && !savingModes && !modesDirty)
                modes = snapshot.modes
            listChanged(false)
            if (bulkPaletteRequested)
                loadAccentColors()
        }

        function handlePaletteLine(line) {
            if (!line)
                return
            try {
                const payload = JSON.parse(line)
                if (payload && payload.updates)
                    mergePaletteUpdates(payload.updates)
            } catch (e) { /* ignore partial lines */ }
        }

        function mergePaletteUpdates(updates) {
            if (!updates || typeof updates !== "object")
                return
            var hasAny = false
            for (var key in updates) {
                pendingPaletteUpdates[key] = updates[key]
                checkedPalettes[key] = true
                hasAny = true
            }
            if (hasAny && !paletteBatchTimer.running)
                paletteBatchTimer.start()
        }

        function flushPaletteUpdates() {
            var next = ({})
            for (var existing in themePalettes)
                next[existing] = themePalettes[existing]
            var changed = false
            for (var key in pendingPaletteUpdates) {
                next[key] = pendingPaletteUpdates[key]
                changed = true
            }
            pendingPaletteUpdates = ({})
            if (!changed)
                return
            listAboutToChange(true)
            themePalettes = next
            listChanged(true)
        }

        function scan() {
            if (scanProcess.running) {
                scanPending = true
                return
            }
            scanPending = false
            snapshotGen += 1
            scanProcess.gen = snapshotGen
            scanProcess.run(["scan"])
        }

        function reload() {
            if (refreshing || busy)
                return
            refreshing = true
            status = ""
            snapshotGen += 1
            refreshProcess.gen = snapshotGen
            refreshProcess.run(["refresh"])
        }

        function showPreview(entry) {
            previewRequest += 1
            previewDelay.stop()
            previewProcess.cancel()
            preview = ""
            previewLoading = false
            pendingPreviewUrl = ""
            pendingPreviewKey = ""

            if (!entry || !entry.key)
                return

            if (entry.repo && !checkedPalettes[entry.key])
                requestSinglePalette(entry)

            const local = String(entry.local || "")
            const cached = String(cachedPreviewPaths[entry.key] || entry.cachedPreview || "")
            const remote = String(entry.remote || "")
            if (local && entry.installed) {
                preview = root.fileUrl(local)
            } else if (cached) {
                preview = root.fileUrl(cached)
            } else if (remote.indexOf("https://omarchy.org/assets/themes/") === 0) {
                pendingPreviewUrl = remote
                pendingPreviewKey = String(entry.key)
                previewLoading = true
                previewDelay.restart()
            }
        }

        function requestSinglePalette(entry) {
            if (!entry || !entry.key || !entry.slug || !entry.repo)
                return
            checkedPalettes[entry.key] = true
            if (paletteOneProcess.running)
                paletteOneProcess.running = false
            paletteOneProcess.command = [
                "/usr/bin/python3", "-B", root.helperPath, "palette-one",
                "--key", String(entry.key),
                "--slug", String(entry.slug),
                "--repo", String(entry.repo)
            ]
            paletteOneProcess.running = true
        }

        function loadAccentColors() {
            bulkPaletteRequested = true
            if (palettesProcess.running)
                return
            paletteLoading = true
            palettesProcess.command = ["/usr/bin/python3", "-B", root.helperPath, "palettes"]
            palettesProcess.running = true
        }

        function toggleFavorite(slug) {
            if (!slug)
                return
            // Optimistically flip locally, then serialize disk writes through the helper.
            var next = favorites.slice()
            const idx = next.indexOf(slug)
            if (idx === -1) next.push(slug)
            else next.splice(idx, 1)
            next.sort()
            favorites = next

            pendingFavoriteSlugs.push(String(slug))
            drainFavoriteQueue()
        }

        function drainFavoriteQueue() {
            if (favoriteProcess.running || !pendingFavoriteSlugs.length)
                return
            const slug = pendingFavoriteSlugs.shift()
            favoriteProcess.run(["favorite", slug])
        }

        // entry null clears the mode's theme.
        function setMode(mode, entry) {
            var next = ({})
            for (var key in modes)
                next[key] = modes[key]
            if (entry && entry.slug)
                next[mode] = { slug: String(entry.slug), repo: String(entry.repo || "") }
            else
                delete next[mode]
            modes = next
            modesDirty = true
            saveModes()
        }

        // Writes the whole set, so rapid toggles coalesce into one write after the running one.
        function saveModes() {
            if (savingModes || !modesDirty)
                return
            modesDirty = false
            savingModes = true
            modeSaveProcess.run(["set-modes", JSON.stringify(modes)])
        }

        function switchMode(name) {
            if (busy)
                return false
            actionName = name === "toggle" ? qsTr("light/dark mode") : qsTr("%1 mode").arg(name)
            busy = true
            status = qsTr("Applying %1…").arg(actionName)
            applyProcess.run(["mode", name])
            return true
        }

        // Omarchy's updater runs in a terminal so the user sees the changes and confirms them.
        function updatePlugin() {
            if (busy)
                return
            const command = "bash " + Commons.Util.shellQuote(root.localPath("scripts/update-plugin.sh"))
                + " " + Commons.Util.shellQuote(root.pluginId)
            Commons.Util.execArgv(["omarchy-launch-floating-terminal-with-presentation", command])
            root.dismiss()
        }

        function apply(key, solidBackground) {
            if (busy || !key)
                return
            var entry = null
            for (var i = 0; i < entries.length; i++) {
                if (entries[i].key === key) {
                    entry = entries[i]
                    break
                }
            }
            if (!entry)
                return

            const palette = themePalettes[key] || ({})
            const background = String(palette.background || "")
            if (solidBackground && !background) {
                status = qsTr("This theme has no known background color.")
                return
            }

            actionName = String(entry.name || entry.slug || key)
            busy = true
            status = entry.installed
                ? qsTr("Applying %1…").arg(actionName)
                : qsTr("Installing %1…").arg(actionName)

            var args = [
                "apply",
                "--slug", String(entry.slug || ""),
                "--repo", String(entry.repo || ""),
                "--background", background
            ]
            if (solidBackground)
                args.push("--solid")
            applyProcess.run(args)
        }
    }

    Timer {
        id: previewDelay
        interval: 140
        repeat: false
        onTriggered: {
            if (!backend.pendingPreviewUrl)
                return
            previewProcess.requestId = backend.previewRequest
            previewProcess.targetKey = backend.pendingPreviewKey
            previewProcess.run(["preview", backend.pendingPreviewUrl])
        }
    }

    Timer {
        id: paletteBatchTimer
        interval: 100
        repeat: false
        onTriggered: backend.flushPaletteUpdates()
    }

    HelperProcess {
        id: scanProcess
        property int gen: 0
        onCompleted: function(exitCode, stdoutText) {
            if (exitCode === 0) {
                const raw = stdoutText.trim()
                if (raw) {
                    try {
                        backend.applySnapshot(JSON.parse(raw), scanProcess.gen)
                    } catch (e) {
                        console.warn("jstxn.theme-gallery: failed to parse scan output:", e)
                    }
                }
            }
            if (backend.scanPending)
                backend.scan()
        }
    }

    HelperProcess {
        id: refreshProcess
        property int gen: 0
        onCompleted: function(exitCode, stdoutText) {
            backend.refreshing = false
            const raw = stdoutText.trim()
            if (exitCode === 0 && raw) {
                try {
                    const snapshot = JSON.parse(raw)
                    if (!backend.busy)
                        backend.status = ""
                    backend.applySnapshot(snapshot, refreshProcess.gen)
                    return
                } catch (e) {
                    console.warn("jstxn.theme-gallery: failed to parse refresh output:", e)
                }
            }
            if (!backend.busy) {
                const hasRemote = backend.entries.some(function(item) { return !!item.remote })
                backend.status = hasRemote
                    ? qsTr("Could not refresh the gallery. Showing the saved list.")
                    : qsTr("The gallery is unavailable. Your installed themes are still listed.")
            }
        }
    }

    HelperProcess {
        id: previewProcess
        property int requestId: 0
        property string targetKey: ""
        onCompleted: function(exitCode, stdoutText) {
            if (previewProcess.requestId !== backend.previewRequest)
                return
            const path = stdoutText.trim()
            if (exitCode === 0 && path) {
                if (previewProcess.targetKey)
                    backend.cachedPreviewPaths[previewProcess.targetKey] = path
                backend.preview = root.fileUrl(path)
            }
            backend.previewLoading = false
        }
    }

    Process {
        id: paletteOneProcess
        running: false
        stdout: SplitParser { onRead: function(line) { backend.handlePaletteLine(line) } }
    }

    Process {
        id: palettesProcess
        running: false
        stdout: SplitParser { onRead: function(line) { backend.handlePaletteLine(line) } }
        onExited: function() {
            backend.flushPaletteUpdates()
            for (var i = 0; i < backend.entries.length; i++) {
                const row = backend.entries[i]
                if (row && row.key)
                    backend.checkedPalettes[row.key] = true
            }
            backend.paletteLoading = false
        }
    }

    HelperProcess {
        id: favoriteProcess
        onCompleted: function(exitCode, stdoutText) {
            if (exitCode === 0) {
                const raw = stdoutText.trim()
                if (raw && !backend.pendingFavoriteSlugs.length) {
                    try {
                        const parsed = JSON.parse(raw)
                        if (Array.isArray(parsed))
                            backend.favorites = parsed
                    } catch (e) { /* keep optimistic state */ }
                }
            } else {
                backend.status = qsTr("Could not save your favorites.")
            }
            backend.drainFavoriteQueue()
        }
    }

    HelperProcess {
        id: modeSaveProcess
        collectStdout: false
        onCompleted: function(exitCode) {
            backend.savingModes = false
            if (exitCode !== 0)
                backend.status = qsTr("Could not save your light and dark mode themes.")
            backend.saveModes()
        }
    }

    HelperProcess {
        id: updateCheckProcess
        onCompleted: function(exitCode, stdoutText) {
            try {
                backend.updateAvailable = exitCode === 0 && JSON.parse(stdoutText).available === true
            } catch (e) {
                backend.updateAvailable = false
            }
        }
    }

    HelperProcess {
        id: applyProcess
        collectStdout: false
        collectStderr: true
        onCompleted: function(exitCode, _stdoutText, stderrText) {
            backend.busy = false
            backend.scan()
            if (exitCode === 0) {
                backend.status = qsTr("Applied %1").arg(backend.actionName)
            } else {
                const lines = stderrText.trim().split("\n")
                const detail = String(lines[lines.length - 1] || "").slice(0, 180)
                backend.status = detail
                    ? qsTr("Could not apply %1. %2").arg(backend.actionName).arg(detail)
                    : qsTr("Could not apply %1.").arg(backend.actionName)
            }
        }
    }

    OverlayWindow {
        id: panel
        shown: root.opened
        WlrLayershell.namespace: "omarchy-theme-gallery"

        readonly property int cardWidth: Math.min(1120, Math.max(760, width - Style.gapsOut * 4), width - Style.gapsOut * 2)
        readonly property int cardHeight: Math.min(720, Math.max(520, height - Style.gapsOut * 4), height - Style.gapsOut * 2)

        onContentRevealedChanged: {
            if (contentRevealed && root.opened)
                Qt.callLater(function() { galleryView.focusList() })
        }

        Rectangle {
            anchors.fill: parent
            color: root.scrimColor
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.dismiss()
        }

        BorderSurface {
            id: card
            width: Math.max(320, panel.cardWidth)
            height: Math.max(320, panel.cardHeight)
            radius: root.cornerRadius
            anchors.centerIn: parent
            color: root.surfaceColor
            borderSpec: root.borderSpec
            padding: 0

            // Absorb clicks inside the card so they don't reach the backdrop MouseArea.
            MouseArea { anchors.fill: parent; onClicked: {} }

            GalleryView {
                id: galleryView
                anchors.fill: parent
                anchors.topMargin: card.contentTopInset
                anchors.rightMargin: card.contentRightInset
                anchors.bottomMargin: card.contentBottomInset
                anchors.leftMargin: card.contentLeftInset
                gallery: backend
                surfaceColor: root.surfaceColor
                recessedColor: root.recessedColor
                foregroundColor: root.foregroundColor
                accentColor: root.accentColor
                cornerRadius: root.cornerRadius
                fontFamily: root.fontFamily
                shortcutsEnabled: root.opened
                onCloseRequested: root.dismiss()
            }
        }
    }
}
