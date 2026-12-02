import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ThemeGalleryModel.js" as Model

Rectangle {
    id: root

    required property var gallery
    property color surfaceColor: "#101315"
    property color recessedColor: "#0b0d0e"
    property color foregroundColor: "#cacccc"
    property color accentColor: "#cacccc"
    property int cornerRadius: 0
    property string fontFamily: "monospace"
    property int fontPixelSize: 12
    property bool shortcutsEnabled: true

    signal closeRequested()

    color: surfaceColor
    radius: cornerRadius

    property string themeFilter: "all"
    property string selectedKey: ""
    property string accentFilter: "all"
    property var savedListPosition: null

    readonly property int themeRowHeight: 28
    readonly property int favoriteSectionHeight: 20
    readonly property int otherSectionHeight: 24
    readonly property int smallRadius: Math.min(4, cornerRadius)
    readonly property var accentOptions: Model.ACCENT_OPTIONS
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var matches: Model.filterEntries(
        gallery ? gallery.entries : [],
        themeFilter,
        accentFilter,
        query,
        gallery ? gallery.favorites : [],
        gallery ? gallery.themePalettes : ({})
    )
    readonly property int favoriteSectionCount: {
        if (themeFilter === "favorites")
            return 0
        var count = 0
        for (var i = 0; i < matches.length; i++) {
            if (isFavorite(matches[i].slug)) count += 1
            else break
        }
        return count
    }
    readonly property bool showFavoritesHeader: favoriteSectionCount > 0
    readonly property bool showOtherHeader: favoriteSectionCount > 0 && favoriteSectionCount < matches.length
    readonly property var selected: Model.findSelected(matches, selectedKey)
    readonly property var selectedPalette: Model.paletteFor(gallery ? gallery.themePalettes : ({}), selected)
    readonly property bool usesSolidBackground: !!(selected && selected.solidBackground)
    readonly property bool isCurrentTheme: !!selected && !!gallery && selected.slug === gallery.active
    readonly property bool canApply: !!selected && !!gallery && !gallery.busy
        && (!isCurrentTheme || solidBackground.checked !== usesSolidBackground)

    readonly property color accent: accentColor
    readonly property color foreground: foregroundColor
    readonly property color recessed: recessedColor
    readonly property color muted: tint(foreground, 0.68)
    readonly property color border: tint(foreground, 0.26)
    readonly property color hover: tint(foreground, 0.08)
    readonly property color selectedFill: tint(accent, 0.14)

    function tint(other, amount) {
        return Qt.rgba(color.r * (1 - amount) + other.r * amount,
                       color.g * (1 - amount) + other.g * amount,
                       color.b * (1 - amount) + other.b * amount, 1)
    }

    function isFavorite(slug) {
        return Model.isFavorite(gallery ? gallery.favorites : [], slug)
    }

    function focusList() {
        themes.forceActiveFocus()
    }

    function closePopup() {
        if (accents.popup.opened)
            accents.popup.close()
    }

    function prepareForOpen(options) {
        if (options && typeof options.filter === "string"
                && (options.filter === "all" || options.filter === "installed" || options.filter === "favorites")) {
            themeFilter = options.filter
        }
        if (options && typeof options.query === "string") {
            search.text = options.query
        } else {
            search.text = ""
        }
        closePopup()
        Qt.callLater(function() { themes.forceActiveFocus() })
    }

    function headerOffsetBefore(index) {
        var extra = 0
        if (showFavoritesHeader)
            extra += favoriteSectionHeight
        if (showOtherHeader && index >= favoriteSectionCount)
            extra += otherSectionHeight
        return extra
    }

    function rememberListPosition() {
        const offset = Math.max(0, themes.contentY - themes.originY)
        const hit = themes.indexAt(8, themes.contentY + 2)
        const idx = hit >= 0 ? hit : Math.floor(offset / themeRowHeight)
        const row = matches[idx]
        const rowStart = idx * themeRowHeight + headerOffsetBefore(idx)
        savedListPosition = {
            key: row ? row.key : "",
            offset: offset,
            subOffset: Math.max(0, offset - rowStart),
            selected: selected ? selected.key : "",
            filter: themeFilter,
            accent: accentFilter,
            query: query
        }
    }

    function restoreListPosition() {
        const saved = savedListPosition
        savedListPosition = null
        if (!saved || !saved.key)
            return
        if (Model.indexOfKey(matches, saved.selected) >= 0)
            selectedKey = saved.selected

        Qt.callLater(function() {
            if (themeFilter !== saved.filter || accentFilter !== saved.accent || query !== saved.query)
                return
            themes.forceLayout()
            const anchor = Model.indexOfKey(matches, saved.key)
            const rawOffset = anchor < 0
                ? saved.offset
                : anchor * themeRowHeight + headerOffsetBefore(anchor) + saved.subOffset
            const maxOffset = Math.max(0, themes.contentHeight - themes.height)
            themes.contentY = themes.originY + Math.min(rawOffset, maxOffset)
        })
    }

    Connections {
        target: root.gallery
        function onListAboutToChange(colorsOnly) {
            if (!colorsOnly || root.accentFilter !== "all")
                root.rememberListPosition()
        }
        function onListChanged(colorsOnly) {
            if (!colorsOnly || root.accentFilter !== "all")
                root.restoreListPosition()
        }
    }

    function setThemeFilter(filter) {
        themeFilter = filter
        themes.forceActiveFocus()
    }

    onSelectedChanged: {
        solidBackground.checked = root.usesSolidBackground
        if (gallery && typeof gallery.showPreview === "function")
            gallery.showPreview(selected || {})
    }

    onUsesSolidBackgroundChanged: {
        solidBackground.checked = root.usesSolidBackground
    }

    function moveSelection(step) {
        if (!matches.length)
            return
        const index = selected ? Model.indexOfKey(matches, selected.key) : 0
        const next = Math.max(0, Math.min(matches.length - 1, index + step))
        selectedKey = matches[next].key
        themes.positionViewAtIndex(next, ListView.Contain)
    }

    function applySelected() {
        if (canApply && gallery)
            gallery.apply(selected.key, solidBackground.checked)
    }

    function toggleFavoriteSlug(slug) {
        if (!slug || !gallery)
            return
        const unfavoritingSelected = isFavorite(slug) && !!selected && selected.slug === slug
        if (unfavoritingSelected) {
            const idx = Model.indexOfKey(matches, selected.key)
            if (idx > 0)
                selectedKey = matches[idx - 1].key
            else if (matches.length > 1)
                selectedKey = matches[1].key
            else
                selectedKey = ""
        } else if (!selectedKey && selected) {
            selectedKey = selected.key
        }
        gallery.toggleFavorite(slug)
        if (unfavoritingSelected && selectedKey) {
            Qt.callLater(function() {
                const nextIdx = Model.indexOfKey(matches, selectedKey)
                if (nextIdx >= 0)
                    themes.positionViewAtIndex(nextIdx, ListView.Contain)
            })
        }
    }

    function handleEscape() {
        if (accents.popup.opened) {
            accents.popup.close()
            themes.forceActiveFocus()
        } else if (search.text) {
            search.clear()
            themes.forceActiveFocus()
        } else if (!gallery || !gallery.busy) {
            root.closeRequested()
        }
    }

    Shortcut {
        sequence: "Ctrl+F"
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled
        onActivated: { search.forceActiveFocus(); search.selectAll() }
    }
    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled
        onActivated: root.handleEscape()
    }
    Shortcut {
        sequence: "Ctrl+R"
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled
        onActivated: if (root.gallery) root.gallery.reload()
    }
    Shortcut {
        sequences: ["Return", "Enter", "Space"]
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled && themes.activeFocus
        autoRepeat: false
        onActivated: root.applySelected()
    }
    Shortcut {
        sequence: "F"
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled && themes.activeFocus && !!root.selected
        autoRepeat: false
        onActivated: root.toggleFavoriteSlug(root.selected.slug)
    }
    Shortcut {
        sequence: "B"
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled && themes.activeFocus && solidBackground.enabled
        autoRepeat: false
        onActivated: solidBackground.toggle()
    }

    component PlainLabel: Label {
        textFormat: Text.PlainText
        font.family: root.fontFamily
        font.pixelSize: root.fontPixelSize
        color: root.foreground
    }

    component SquareButton: Button {
        id: button
        property bool framed: true
        hoverEnabled: true
        implicitHeight: 28
        leftPadding: 10
        rightPadding: 10
        topPadding: 4
        bottomPadding: 4
        font.family: root.fontFamily
        font.pixelSize: root.fontPixelSize
        contentItem: Text {
            text: button.text
            textFormat: Text.PlainText
            font: button.font
            color: !button.enabled ? root.muted
                   : button.highlighted || button.checked ? root.accent : root.foreground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: root.smallRadius
            color: button.down ? root.tint(root.accent, 0.24)
                   : !button.framed ? (button.hovered ? root.hover : "transparent")
                   : button.checked || button.highlighted ? root.selectedFill
                   : button.hovered || button.activeFocus ? root.hover : "transparent"
            border.width: 1
            border.color: button.enabled && button.activeFocus ? root.accent
                          : !button.framed ? "transparent"
                          : button.enabled && button.highlighted ? root.accent : root.border
        }
    }

    component FavoriteButton: SquareButton {
        id: favorite
        property string themeSlug
        readonly property bool starred: root.isFavorite(themeSlug)
        text: starred ? "★" : "☆"
        highlighted: starred
        font.pixelSize: 16
        implicitWidth: 28
        leftPadding: 4
        rightPadding: 4
        Accessible.name: starred ? qsTr("Remove from favorites") : qsTr("Add to favorites")
        ToolTip.text: Accessible.name
        ToolTip.visible: hovered && enabled
        ToolTip.delay: 500
        onClicked: root.toggleFavoriteSlug(themeSlug)
    }

    component FilterButton: SquareButton {
        required property string value
        Layout.fillWidth: true
        leftPadding: 6
        rightPadding: 6
        font.pixelSize: 11
        checkable: true
        checked: root.themeFilter === value
        onClicked: root.setThemeFilter(value)
    }

    component ColorBox: Rectangle {
        implicitWidth: 12
        implicitHeight: 12
        radius: Math.min(2, root.smallRadius)
        border.width: 1
        border.color: root.border
    }

    component PaletteChip: RowLayout {
        id: chip
        required property string label
        property string hex
        spacing: 6
        PlainLabel { text: chip.label; color: root.muted }
        ColorBox { color: chip.hex || "transparent" }
        PlainLabel { text: chip.hex || qsTr("Unknown") }
    }

    component Divider: Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: root.border
    }

    component KeyHint: Row {
        id: hint
        required property string keys
        required property string label
        spacing: 5
        Rectangle {
            width: keyLabel.implicitWidth + 10
            height: 18
            radius: Math.min(2, root.smallRadius)
            color: root.color
            border.width: 1
            border.color: root.border
            anchors.verticalCenter: parent.verticalCenter
            PlainLabel {
                id: keyLabel
                anchors.centerIn: parent
                text: hint.keys
                font.pixelSize: 10
            }
        }
        PlainLabel {
            anchors.verticalCenter: parent.verticalCenter
            text: hint.label
            color: root.muted
            font.pixelSize: 11
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        anchors.bottomMargin: 8
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 262
                Layout.minimumWidth: 216
                Layout.fillHeight: true
                color: root.color
                radius: root.smallRadius
                border.width: 1
                border.color: root.border

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        PlainLabel {
                            Layout.fillWidth: true
                            text: qsTr("Themes")
                            font.pixelSize: 14
                            font.bold: true
                        }
                        PlainLabel {
                            text: root.gallery && root.gallery.paletteLoading ? qsTr("Loading colors…")
                                  : qsTr("%n theme(s)", "", root.matches.length)
                            color: root.muted
                        }
                    }

                    TextField {
                        id: search
                        objectName: "search-input"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        padding: 6
                        leftPadding: 8
                        font.family: root.fontFamily
                        font.pixelSize: root.fontPixelSize
                        color: root.foreground
                        placeholderTextColor: root.muted
                        selectionColor: root.accent
                        selectedTextColor: root.color
                        placeholderText: qsTr("Search themes")
                        selectByMouse: true
                        background: Rectangle {
                            radius: root.smallRadius
                            color: root.recessed
                            border.width: 1
                            border.color: search.activeFocus ? root.accent : root.border
                        }
                        Keys.onDownPressed: { themes.forceActiveFocus(); root.moveSelection(1) }
                        Keys.onUpPressed: { themes.forceActiveFocus(); root.moveSelection(-1) }
                        onAccepted: root.applySelected()
                        Accessible.name: qsTr("Search themes")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        FilterButton { text: qsTr("All"); value: "all" }
                        FilterButton { text: qsTr("Installed"); value: "installed" }
                        FilterButton { objectName: "favorites-filter"; text: qsTr("Favorites"); value: "favorites" }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        PlainLabel { text: qsTr("Accent"); color: root.muted }
                        ComboBox {
                            id: accents
                            objectName: "accent-filter"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            model: root.accentOptions
                            textRole: "name"
                            valueRole: "key"
                            font.family: root.fontFamily
                            font.pixelSize: 11
                            Accessible.name: qsTr("Accent color")
                            onActivated: {
                                root.accentFilter = currentValue
                                root.selectedKey = ""
                                themes.positionViewAtBeginning()
                                themes.forceActiveFocus()
                            }

                            contentItem: RowLayout {
                                spacing: 6
                                ColorBox { color: root.accentOptions[accents.currentIndex] ? root.accentOptions[accents.currentIndex].swatch : "transparent" }
                                PlainLabel {
                                    Layout.fillWidth: true
                                    text: accents.displayText
                                    font: accents.font
                                }
                            }
                            rightPadding: 22
                            leftPadding: 8

                            indicator: PlainLabel {
                                x: accents.width - width - 8
                                y: (accents.height - height) / 2
                                text: "▾"
                            }

                            background: Rectangle {
                                radius: root.smallRadius
                                color: accents.down ? root.hover : root.recessed
                                border.width: 1
                                border.color: accents.activeFocus ? root.accent : root.border
                            }

                            delegate: ItemDelegate {
                                id: swatchOption
                                required property var modelData
                                required property int index
                                objectName: "accent-option-" + modelData.key
                                width: accents.popup.availableWidth
                                height: 26
                                leftPadding: 8
                                rightPadding: 8
                                topPadding: 0
                                bottomPadding: 0
                                highlighted: accents.highlightedIndex === index
                                readonly property bool emphasized: highlighted || hovered
                                hoverEnabled: true
                                Accessible.name: modelData.name
                                contentItem: RowLayout {
                                    spacing: 6
                                    ColorBox { color: swatchOption.modelData.swatch }
                                    PlainLabel {
                                        Layout.fillWidth: true
                                        text: swatchOption.modelData.name
                                        color: swatchOption.emphasized ? root.accent : root.foreground
                                        font: accents.font
                                    }
                                }
                                background: Rectangle {
                                    color: swatchOption.emphasized ? root.selectedFill : "transparent"
                                }
                            }

                            popup: Popup {
                                y: accents.height + 2
                                width: accents.width
                                padding: 1
                                onOpened: if (root.gallery) root.gallery.loadAccentColors()
                                background: Rectangle {
                                    radius: root.smallRadius
                                    color: root.recessed
                                    border.width: 1
                                    border.color: root.border
                                }
                                contentItem: ListView {
                                    implicitHeight: contentHeight
                                    model: accents.popup.visible ? accents.delegateModel : null
                                    currentIndex: accents.highlightedIndex
                                    clip: true
                                }
                            }
                        }
                    }

                    Divider {}

                    ListView {
                        id: themes
                        objectName: "theme-list"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: root.matches
                        clip: true
                        reuseItems: true
                        focus: true
                        activeFocusOnTab: true
                        keyNavigationEnabled: false
                        Accessible.name: qsTr("Theme list")
                        Keys.onDownPressed: root.moveSelection(1)
                        Keys.onUpPressed: root.moveSelection(-1)
                        Keys.onRightPressed: root.moveSelection(1)
                        Keys.onLeftPressed: root.moveSelection(-1)
                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            padding: 0
                            width: 4
                            contentItem: Rectangle { implicitWidth: 4; color: root.border }
                        }

                        delegate: Column {
                            id: delegateWrap
                            required property var modelData
                            required property int index
                            readonly property bool isFavHeader: root.showFavoritesHeader && index === 0
                            readonly property bool isOtherHeader: root.showOtherHeader && index === root.favoriteSectionCount
                            width: themes.width - 5

                            Item {
                                objectName: delegateWrap.isFavHeader ? "section-header-favorites"
                                            : delegateWrap.isOtherHeader ? "section-header-other" : ""
                                visible: delegateWrap.isFavHeader || delegateWrap.isOtherHeader
                                width: parent.width
                                height: delegateWrap.isFavHeader ? root.favoriteSectionHeight
                                        : delegateWrap.isOtherHeader ? root.otherSectionHeight : 0

                                RowLayout {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    anchors.bottomMargin: 4
                                    spacing: 6

                                    PlainLabel {
                                        text: delegateWrap.isFavHeader ? qsTr("FAVORITES")
                                              : (root.themeFilter === "installed" ? qsTr("INSTALLED") : qsTr("ALL THEMES"))
                                        color: delegateWrap.isFavHeader ? root.accent : root.muted
                                        font.pixelSize: 10
                                        font.bold: delegateWrap.isFavHeader
                                        font.letterSpacing: 0.6
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: delegateWrap.isFavHeader ? root.tint(root.accent, 0.35) : root.border
                                    }
                                }
                            }

                            ItemDelegate {
                                id: row
                                width: parent.width
                                height: root.themeRowHeight
                                leftPadding: 8
                                rightPadding: 8
                                topPadding: 0
                                bottomPadding: 0
                                hoverEnabled: true
                                highlighted: !!root.selected && root.selected.key === delegateWrap.modelData.key
                                Accessible.name: delegateWrap.modelData.installed ? qsTr("%1, installed").arg(delegateWrap.modelData.name)
                                                                                  : delegateWrap.modelData.name
                                onClicked: { root.selectedKey = delegateWrap.modelData.key; themes.forceActiveFocus() }
                                background: Rectangle {
                                    color: row.highlighted ? root.selectedFill : row.hovered ? root.hover : "transparent"
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: 2
                                        color: root.accent
                                        visible: row.highlighted
                                    }
                                }
                                contentItem: RowLayout {
                                    spacing: 6
                                    PlainLabel {
                                        Layout.fillWidth: true
                                        text: delegateWrap.modelData.name
                                        elide: Text.ElideRight
                                        color: row.highlighted ? root.accent : root.foreground
                                    }
                                    PlainLabel {
                                        objectName: "installed-mark-" + delegateWrap.modelData.key
                                        visible: !!delegateWrap.modelData.installed
                                        text: "✓"
                                        color: root.accent
                                        Accessible.ignored: true
                                    }
                                    Item {
                                        Layout.preferredWidth: 28
                                        Layout.fillHeight: true
                                        FavoriteButton {
                                            objectName: "row-favorite-" + delegateWrap.modelData.slug
                                            anchors.fill: parent
                                            themeSlug: delegateWrap.modelData.slug
                                            framed: false
                                            focusPolicy: Qt.NoFocus
                                            visible: starred || row.highlighted || row.hovered || hovered
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    spacing: 10
                    PlainLabel {
                        objectName: "preview-title"
                        Layout.fillWidth: true
                        text: root.selected ? root.selected.name
                              : root.themeFilter === "favorites" && !root.query ? qsTr("No favorites yet")
                              : qsTr("No matching themes")
                        elide: Text.ElideRight
                        font.pixelSize: 16
                        font.bold: true
                    }
                    PlainLabel {
                        text: !root.selected ? "" : root.isCurrentTheme ? qsTr("Current theme")
                              : root.selected.installed ? qsTr("Installed") : qsTr("Community")
                        color: root.muted
                    }
                    SquareButton {
                        text: root.gallery && root.gallery.refreshing ? qsTr("Refreshing…") : qsTr("Refresh")
                        enabled: !!root.gallery && !root.gallery.refreshing && !root.gallery.busy
                        onClicked: if (root.gallery) root.gallery.reload()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: root.recessed
                    radius: root.smallRadius
                    border.width: 1
                    border.color: root.border
                    clip: true
                    Image {
                        id: previewImage
                        anchors.fill: parent
                        anchors.margins: 1
                        source: root.gallery ? root.gallery.preview : ""
                        sourceSize.width: Math.min(1600, Math.max(1, parent.width * Screen.devicePixelRatio))
                        asynchronous: true
                        fillMode: Image.PreserveAspectFit
                        Accessible.name: qsTr("Theme preview")
                    }
                    PlainLabel {
                        anchors.centerIn: parent
                        visible: root.selected !== null && previewImage.status !== Image.Ready
                        text: (root.gallery && root.gallery.previewLoading) || previewImage.status === Image.Loading
                              ? qsTr("Loading preview…")
                              : qsTr("Preview unavailable")
                        color: root.muted
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: !!root.selected
                    spacing: 18
                    PaletteChip {
                        objectName: "preview-accent"
                        label: qsTr("Accent")
                        hex: root.selectedPalette.accent || ""
                    }
                    PaletteChip {
                        objectName: "preview-background"
                        label: qsTr("Background")
                        hex: root.selectedPalette.background || ""
                    }
                    Item { Layout.fillWidth: true }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    PlainLabel {
                        objectName: "status-label"
                        Layout.fillWidth: true
                        text: root.gallery
                              ? (root.gallery.status || (root.gallery.refreshing ? qsTr("Checking the official gallery…") : ""))
                              : ""
                        elide: Text.ElideRight
                        color: root.muted
                    }
                    CheckBox {
                        id: solidBackground
                        objectName: "solid-background"
                        visible: !!root.selected
                        enabled: !!root.gallery && !root.gallery.busy
                                 && (!!root.selectedPalette.background || root.usesSolidBackground)
                        checked: root.usesSolidBackground
                        text: qsTr("Solid background")
                        font.family: root.fontFamily
                        font.pixelSize: root.fontPixelSize
                        focusPolicy: Qt.TabFocus
                        hoverEnabled: true
                        spacing: 6
                        padding: 4
                        indicator: Rectangle {
                            implicitWidth: 13
                            implicitHeight: 13
                            radius: Math.min(2, root.smallRadius)
                            x: solidBackground.leftPadding
                            y: (solidBackground.height - height) / 2
                            border.width: 1
                            border.color: solidBackground.enabled && (solidBackground.checked
                                          || solidBackground.hovered || solidBackground.activeFocus)
                                          ? root.accent : root.border
                            color: solidBackground.checked ? root.selectedFill : "transparent"
                            PlainLabel {
                                anchors.centerIn: parent
                                text: "✓"
                                visible: solidBackground.checked
                                color: solidBackground.enabled ? root.accent : root.muted
                                font.pixelSize: 11
                            }
                        }
                        contentItem: PlainLabel {
                            leftPadding: solidBackground.indicator.width + solidBackground.spacing
                            text: solidBackground.text
                            font: solidBackground.font
                            color: solidBackground.enabled ? root.foreground : root.muted
                            verticalAlignment: Text.AlignVCenter
                        }
                        ToolTip.text: root.selectedPalette.background
                                      ? qsTr("Use the theme’s background color as wallpaper (B)")
                                      : qsTr("No background color is available for this theme")
                        ToolTip.visible: hovered
                        ToolTip.delay: 500
                    }
                    FavoriteButton {
                        objectName: "selected-favorite"
                        themeSlug: root.selected ? root.selected.slug : ""
                        visible: !!root.selected
                    }
                    SquareButton {
                        objectName: "apply-theme"
                        text: root.isCurrentTheme
                              ? (solidBackground.checked !== root.usesSolidBackground
                                 ? qsTr("Apply background") : qsTr("Current theme"))
                              : root.selected && root.selected.installed ? qsTr("Apply theme") : qsTr("Install and apply")
                        highlighted: true
                        enabled: root.canApply
                        onClicked: root.applySelected()
                    }
                }
            }
        }

        Rectangle {
            id: shortcutsFooter
            objectName: "shortcuts-footer"
            Layout.fillWidth: true
            implicitHeight: shortcutsFlow.implicitHeight + 8
            color: root.recessed
            radius: root.smallRadius
            border.width: 1
            border.color: root.border

            Flow {
                id: shortcutsFlow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 12

                KeyHint { keys: "↑↓"; label: qsTr("Navigate") }
                KeyHint { keys: "Enter/Space"; label: qsTr("Apply") }
                KeyHint { keys: "F"; label: qsTr("Favorite") }
                KeyHint { keys: "B"; label: qsTr("Solid bg") }
                KeyHint { keys: "Ctrl+F"; label: qsTr("Search") }
                KeyHint { keys: "Ctrl+R"; label: qsTr("Refresh") }
                KeyHint { keys: "Esc"; label: qsTr("Close") }
            }
        }
    }
}
