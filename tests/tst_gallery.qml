import QtQuick
import QtTest
import ".."

Item {
    id: harness
    width: 1120
    height: 720

    Component {
        id: fixtureComponent

        Item {
            id: host
            width: 1120
            height: 720
            property alias gallery: fixture
            property alias view: galleryView
            property int closeCount: 0

            QtObject {
                id: fixture
                property var entries: [
                    { key: "everforest", slug: "everforest", name: "Everforest", installed: true, solidBackground: false },
                    { key: "archwave", slug: "archwave", name: "Archwave", installed: false, solidBackground: false }
                ]
                property var favorites: []
                property var modes: ({})
                property bool updateAvailable: false
                property int updateRequests: 0
                property string active: "everforest"
                property string status: ""
                property url preview: ""
                property bool refreshing: false
                property bool busy: false
                property bool previewLoading: false
                property bool paletteLoading: false
                property var themePalettes: ({
                    everforest: { background: "#2D353B" },
                    archwave: { background: "#231D4B" }
                })

                property var requests: []
                property bool solidRequested: false
                property int paletteRequests: 0

                signal listAboutToChange(bool colorsOnly)
                signal listChanged(bool colorsOnly)

                function showPreview(entry) {}
                function reload() {}
                function loadAccentColors() { paletteRequests += 1 }
                function apply(key, solidBackground) {
                    var next = requests.slice()
                    next.push(key)
                    requests = next
                    solidRequested = solidBackground
                }
                function toggleFavorite(slug) {
                    var next = favorites.slice()
                    var idx = next.indexOf(slug)
                    if (idx === -1) next.push(slug)
                    else next.splice(idx, 1)
                    favorites = next
                }
                function updatePlugin() { updateRequests += 1 }
                function setMode(mode, entry) {
                    var next = ({})
                    for (var key in modes)
                        next[key] = modes[key]
                    if (entry) next[mode] = { slug: entry.slug, repo: entry.repo || "" }
                    else delete next[mode]
                    modes = next
                }
                function replaceEntries(next) {
                    listAboutToChange(false)
                    entries = next
                    listChanged(false)
                }
            }

            GalleryView {
                id: galleryView
                anchors.fill: parent
                gallery: fixture
                surfaceColor: "#2d353b"
                recessedColor: "#21272c"
                foregroundColor: "#d3c6aa"
                accentColor: "#7fbbb3"
                cornerRadius: 0
                onCloseRequested: host.closeCount += 1
            }
        }
    }

    TestCase {
        id: tests
        name: "GalleryViewTest"
        when: windowShown

        function findItem(parent, name) {
            if (!parent)
                return null
            if (parent.objectName === name)
                return parent
            var children = parent.children || []
            for (var i = 0; i < children.length; i++) {
                var hit = findItem(children[i], name)
                if (hit)
                    return hit
            }
            return null
        }

        function createHost() {
            var host = createTemporaryObject(fixtureComponent, harness)
            verify(host !== null)
            host.view.focusList()
            waitForRendering(host)
            return host
        }

        function test_activateHighlightedTheme() {
            var host = createHost()
            keyClick(Qt.Key_Down)

            var installed = findItem(host.view, "installed-mark-everforest")
            var community = findItem(host.view, "installed-mark-archwave")
            verify(installed && installed.visible)
            verify(community && !community.visible)
            compare(installed.text, "✓")
            compare(findItem(host.view, "active-mark-everforest").text, "●")
            compare(findItem(host.view, "active-mark-archwave").text, "")

            keyClick(Qt.Key_Return)
            compare(host.gallery.requests, ["archwave"])
            verify(!host.gallery.solidRequested)

            host.gallery.active = ""
            compare(findItem(host.view, "active-mark-everforest").text, "")
            keyClick(Qt.Key_Up)
            keyClick(Qt.Key_Enter, Qt.KeypadModifier)
            compare(host.gallery.requests, ["archwave", "everforest"])
        }

        function test_appliesSolidBackgroundForHighlightedTheme() {
            var host = createHost()
            var next = host.gallery.entries.slice()
            next.push({ key: "unknown", slug: "unknown", name: "Unknown Palette", installed: false, solidBackground: false })
            host.gallery.entries = next

            var solid = findItem(host.view, "solid-background")
            var apply = findItem(host.view, "apply-theme")
            verify(solid && apply)
            verify(!apply.enabled)

            keyClick(Qt.Key_Down)
            verify(solid.enabled && !solid.checked)
            keyClick(Qt.Key_B)
            verify(solid.checked)
            keyClick(Qt.Key_B)
            verify(!solid.checked)
            keyClick(Qt.Key_B)
            verify(solid.checked)
            compare(host.gallery.requests.length, 0)

            keyClick(Qt.Key_Space)
            compare(host.gallery.requests, ["archwave"])
            verify(host.gallery.solidRequested)

            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_B)
            verify(!solid.enabled && !solid.checked)
            verify(apply.enabled)
            keyClick(Qt.Key_Return)
            compare(host.gallery.requests[host.gallery.requests.length - 1], "unknown")
            verify(!host.gallery.solidRequested)

            keyClick(Qt.Key_Up)
            keyClick(Qt.Key_Up)
            mouseClick(solid)
            compare(apply.text, "Apply background")
            mouseClick(apply)
            compare(host.gallery.requests[host.gallery.requests.length - 1], "everforest")
            verify(host.gallery.solidRequested)

            // Typing inside search must not trigger list shortcuts.
            keyClick(Qt.Key_F, Qt.ControlModifier)
            keyClick(Qt.Key_B)
            keyClick(Qt.Key_Space)
            keyClick(Qt.Key_B)
            compare(host.view.query, "b b")
            compare(host.gallery.requests.length, 3)
        }

        function test_favoriteWithFOnlyInList() {
            var host = createHost()
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_F)
            compare(host.gallery.favorites, ["archwave"])
            keyClick(Qt.Key_F)
            compare(host.gallery.favorites, [])

            keyClick(Qt.Key_F, Qt.ControlModifier)
            keyClick(Qt.Key_F)
            compare(host.view.query, "f")
            compare(host.gallery.favorites, [])
            compare(host.gallery.requests, [])
        }

        function test_lightAndDarkModeThemes() {
            var host = createHost()
            var light = findItem(host.view, "light-mode")
            var dark = findItem(host.view, "dark-mode")
            verify(light && dark)

            keyClick(Qt.Key_L)
            compare(host.gallery.modes.light.slug, "everforest")
            verify(light.checked && !dark.checked)
            keyClick(Qt.Key_L)
            verify(host.gallery.modes.light === undefined)
            verify(!light.checked)
            keyClick(Qt.Key_D)
            compare(host.gallery.modes.dark.slug, "everforest")
            verify(dark.checked)

            // Checkboxes follow the highlighted theme; clicking saves it right away.
            keyClick(Qt.Key_Down)
            verify(!dark.checked)
            mouseClick(light)
            compare(host.gallery.modes.light.slug, "archwave")
            compare(host.gallery.modes.dark.slug, "everforest")
            verify(light.checked)
            keyClick(Qt.Key_Up)
            verify(dark.checked && !light.checked)
            compare(host.gallery.requests, [])

            // Typing inside search must not change modes.
            keyClick(Qt.Key_F, Qt.ControlModifier)
            keyClick(Qt.Key_D)
            keyClick(Qt.Key_L)
            compare(host.view.query, "dl")
            compare(host.gallery.modes.dark.slug, "everforest")
            compare(host.gallery.modes.light.slug, "archwave")
        }

        function test_updateButtonOnlyWhenUpdateAvailable() {
            var host = createHost()
            var update = findItem(host.view, "update-plugin")
            verify(update && !update.visible)

            host.gallery.updateAvailable = true
            tryVerify(function() { return update.visible && update.enabled })
            mouseClick(update)
            compare(host.gallery.updateRequests, 1)

            // No update mid-apply: the shell restart that follows would cut the apply off.
            host.gallery.busy = true
            verify(!update.enabled)
        }

        function test_tabCyclesThemeFilter() {
            var host = createHost()
            var list = findItem(host.view, "theme-list")
            keyClick(Qt.Key_Tab)
            compare(host.view.themeFilter, "installed")
            tryCompare(list, "count", 1)
            keyClick(Qt.Key_Tab)
            compare(host.view.themeFilter, "favorites")
            keyClick(Qt.Key_Tab)
            compare(host.view.themeFilter, "all")
            verify(list.activeFocus)

            // Shift+Tab still moves focus instead of switching tabs.
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier)
            compare(host.view.themeFilter, "all")
            verify(!list.activeFocus)
        }

        function test_favoriteFromRowAndFilter() {
            var host = createHost()
            tryVerify(function() { return findItem(host.view, "row-favorite-archwave") !== null })
            var rowStar = findItem(host.view, "row-favorite-archwave")
            var selectedRowStar = findItem(host.view, "row-favorite-everforest")
            verify(selectedRowStar && selectedRowStar.visible)
            verify(!rowStar.visible)

            mouseMove(rowStar, -40, rowStar.height / 2)
            tryVerify(function() { return rowStar.visible })
            mouseClick(rowStar)
            compare(host.gallery.favorites, ["archwave"])
            compare(host.view.selected.key, "everforest")
            compare(host.view.matches[0].key, "archwave")
            compare(host.gallery.requests, [])
            // Starred rows keep their filled star visible after hover leaves.
            mouseMove(host.view, 2, 2)
            tryVerify(function() { return findItem(host.view, "row-favorite-archwave").visible })
            compare(findItem(host.view, "row-favorite-archwave").text, "★")

            var filter = findItem(host.view, "favorites-filter")
            var list = findItem(host.view, "theme-list")
            var footerStar = findItem(host.view, "selected-favorite")
            verify(filter && list && footerStar)

            mouseClick(filter)
            tryCompare(list, "count", 1)
            compare(footerStar.text, "★")
            mouseClick(footerStar)
            tryCompare(list, "count", 0)
            compare(host.gallery.favorites, [])
            compare(host.gallery.requests, [])
        }

        function test_filtersAccentAndKeepsUnknownUnderAll() {
            var host = createHost()
            var next = host.gallery.entries.slice()
            next.push({ key: "unknown", slug: "unknown", name: "Unknown Palette", installed: false, solidBackground: false })
            host.gallery.entries = next
            host.gallery.themePalettes = {
                everforest: { accent: "#7FBBB3", background: "#2D353B", family: "teal" },
                archwave: { accent: "#727272", background: "#050709", family: "neutral" }
            }

            var selector = findItem(host.view, "accent-filter")
            var list = findItem(host.view, "theme-list")
            verify(selector && list)
            compare(list.count, 3)

            mouseClick(selector)
            tryVerify(function() { return findItem(selector.popup.contentItem, "accent-option-neutral") !== null })
            compare(host.gallery.paletteRequests, 1)
            mouseClick(findItem(selector.popup.contentItem, "accent-option-neutral"))
            tryCompare(list, "count", 1)
            compare(findItem(host.view, "preview-accent").hex, "#727272")
            compare(findItem(host.view, "preview-background").hex, "#050709")

            mouseClick(selector)
            tryVerify(function() { return findItem(selector.popup.contentItem, "accent-option-all") !== null })
            mouseClick(findItem(selector.popup.contentItem, "accent-option-all"))
            tryCompare(list, "count", 3)
        }

        function test_keepsPlaceWhenInstallationRefreshesList() {
            var host = createHost()
            var many = []
            for (var i = 0; i < 90; i++) {
                var slug = "theme-" + i
                many.push({ key: slug, slug: slug, name: slug, installed: false, solidBackground: false })
            }
            host.gallery.entries = many
            var list = findItem(host.view, "theme-list")
            verify(list)

            for (var j = 0; j < 52; j++)
                keyClick(Qt.Key_Down)
            tryCompare(host.view, "selectedKey", "theme-52")

            var offset = list.contentY - list.originY
            verify(offset > 0)
            keyClick(Qt.Key_Return)
            compare(host.gallery.requests, ["theme-52"])

            var installed = many.slice()
            installed[52] = { key: "theme-52", slug: "theme-52", name: "theme-52", installed: true, solidBackground: false }
            installed.unshift({ key: "new", slug: "new", name: "New", installed: true, solidBackground: false })
            host.gallery.replaceEntries(installed)
            tryVerify(function() { return Math.abs((list.contentY - list.originY) - (offset + 28)) < 1 })
            compare(host.view.selectedKey, "theme-52")
        }

        function test_pageKeysMoveByScreenful() {
            var host = createHost()
            var many = []
            for (var i = 0; i < 90; i++)
                many.push({ key: "theme-" + i, slug: "theme-" + i, name: "theme-" + i, installed: false, solidBackground: false })
            host.gallery.entries = many
            var page = host.view.pageRows
            verify(page > 1)

            keyClick(Qt.Key_PageDown)
            compare(host.view.selectedKey, "theme-" + page)
            keyClick(Qt.Key_PageDown)
            compare(host.view.selectedKey, "theme-" + (2 * page))
            keyClick(Qt.Key_PageUp)
            compare(host.view.selectedKey, "theme-" + page)

            keyClick(Qt.Key_End)
            compare(host.view.selectedKey, "theme-89")
            keyClick(Qt.Key_Home)
            compare(host.view.selectedKey, "theme-0")

            // Paging clamps at the ends of the list.
            for (var j = 0; j < 10; j++)
                keyClick(Qt.Key_PageDown)
            compare(host.view.selectedKey, "theme-89")
            for (var k = 0; k < 10; k++)
                keyClick(Qt.Key_PageUp)
            compare(host.view.selectedKey, "theme-0")
        }

        function test_markupShapedStringsStayPlainText() {
            var host = createHost()
            var evil = "<img src=\"https://example.invalid/tracker\"><b>Injected</b>"
            host.gallery.entries = [
                { key: "evil", slug: "evil", name: evil, installed: false, solidBackground: false }
            ]
            host.gallery.status = evil
            waitForRendering(host)

            var title = findItem(host.view, "preview-title")
            var status = findItem(host.view, "status-label")
            verify(title && status)
            compare(title.textFormat, Text.PlainText)
            compare(status.textFormat, Text.PlainText)
            compare(title.text, evil)
            compare(status.text, evil)
        }

        function test_favoritesSortFirstInList() {
            var host = createHost()
            host.gallery.entries = [
                { key: "alpha", slug: "alpha", name: "Alpha", installed: true,  solidBackground: false },
                { key: "bravo", slug: "bravo", name: "Bravo", installed: false, solidBackground: false },
                { key: "charlie", slug: "charlie", name: "Charlie", installed: true, solidBackground: false },
                { key: "delta", slug: "delta", name: "Delta", installed: false, solidBackground: false }
            ]
            host.gallery.favorites = ["delta", "bravo"]

            var keys = host.view.matches.map(function(item) { return item.key })
            compare(keys, ["bravo", "delta", "alpha", "charlie"])
            tryVerify(function() { return findItem(host.view, "section-header-favorites") !== null })
            verify(findItem(host.view, "section-header-favorites").visible)
            verify(findItem(host.view, "section-header-other") !== null)
            verify(findItem(host.view, "section-header-other").visible)

            host.view.setThemeFilter("favorites")
            waitForRendering(host)
            verify(findItem(host.view, "section-header-favorites") === null)

            host.view.setThemeFilter("installed")
            var installedKeys = host.view.matches.map(function(item) { return item.key })
            compare(installedKeys, ["alpha", "charlie"])
            verify(findItem(host.view, "section-header-favorites") === null)
        }

        function test_unfavoriteMovesSelectionToItemAbove() {
            var host = createHost()
            var many = [
                { key: "amber",   slug: "amber",   name: "Amber",   installed: false, solidBackground: false },
                { key: "basalt",  slug: "basalt",  name: "Basalt",  installed: false, solidBackground: false },
                { key: "cedar",   slug: "cedar",   name: "Cedar",   installed: false, solidBackground: false }
            ]
            for (var i = 0; i < 40; i++) {
                var id = "item-" + (i < 10 ? "0" + i : i)
                many.push({ key: id, slug: id, name: "Item " + i, installed: false, solidBackground: false })
            }
            many.push({ key: "zebra", slug: "zebra", name: "Zebra", installed: false, solidBackground: false })
            host.gallery.entries = many
            host.gallery.favorites = ["amber", "cedar", "zebra"]
            waitForRendering(host)

            // Order: [amber, cedar, zebra, basalt, item-00, ...]
            // Select zebra (idx 2) and unfavorite via F -> selection moves to cedar (item above), not bottom of list.
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Down)
            compare(host.view.selected.key, "zebra")
            keyClick(Qt.Key_F)
            compare(host.view.selected.key, "cedar")
            compare(host.gallery.favorites, ["amber", "cedar"])

            // Unfavorite amber (idx 0) -> selection moves to cedar (next remaining item at top).
            keyClick(Qt.Key_Up)
            compare(host.view.selected.key, "amber")
            keyClick(Qt.Key_F)
            compare(host.view.selected.key, "cedar")

            // Unfavorite last remaining favorite (cedar, idx 0) -> selection moves to top of ALL THEMES (amber).
            keyClick(Qt.Key_F)
            compare(host.gallery.favorites, [])
            compare(host.view.selected.key, "amber")
        }

        function test_escapeClearsSearchThenClosesEvenWhileBusy() {
            var host = createHost()
            keyClick(Qt.Key_F, Qt.ControlModifier)
            keyClick(Qt.Key_E)
            compare(host.view.query, "e")

            keyClick(Qt.Key_Escape)
            compare(host.view.query, "")
            compare(host.closeCount, 0)

            // A stalled apply must never trap the user behind the overlay.
            host.gallery.busy = true
            keyClick(Qt.Key_Escape)
            compare(host.closeCount, 1)
        }
    }
}
