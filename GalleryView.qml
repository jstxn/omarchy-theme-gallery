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

    function paletteFor(item) {
        return Model.paletteFor(gallery ? gallery.themePalettes : ({}), item)
    }

    function focusList() {
        themes.forceActiveFocus()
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
        if (accents.popup.opened)
            accents.popup.close()
        Qt.callLater(function() { themes.forceActiveFocus() })
    }

    function rememberListPosition() {
        const offset = Math.max(0, themes.contentY - themes.originY)
        const row = matches[Math.floor(offset / themeRowHeight)]
        savedListPosition = {
            key: row ? row.key : "",
            offset: offset,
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
            const offset = Model.computeRestoredOffset(
                matches, saved, themeRowHeight, themes.contentHeight, themes.height
            )
            if (offset >= 0)
                themes.contentY = themes.originY + offset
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
        onActivated: if (root.gallery) root.gallery.toggleFavorite(root.selected.slug)
    }
    Shortcut {
        sequence: "B"
        context: Qt.WindowShortcut
        enabled: root.shortcutsEnabled && themes.activeFocus && solidBackground.enabled
        autoRepeat: false
        onActivated: solidBackground.toggle()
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
        onClicked: if (root.gallery) root.gallery.toggleFavorite(themeSlug)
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
        Label {
            text: chip.label
            textFormat: Text.PlainText
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: root.fontPixelSize
        }
        ColorBox { color: chip.hex || "transparent" }
        Label {
            text: chip.hex || qsTr("Unknown")
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: root.fontPixelSize
        }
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
            Text {
                id: keyLabel
                anchors.centerIn: parent
                text: hint.keys
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: 10
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: hint.label
            textFormat: Text.PlainText
            color: root.muted
            font.family: root.fontFamily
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
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Themes")
                        textFormat: Text.PlainText
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Label {
                        text: root.gallery && root.gallery.paletteLoading ? qsTr("Loading colors…")
                              : qsTr("%n theme(s)", "", root.matches.length)
                        textFormat: Text.PlainText
                        color: root.muted
                        font.family: root.fontFamily
                        font.pixelSize: root.fontPixelSize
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
                    Label {
                        text: qsTr("Accent")
                        textFormat: Text.PlainText
                        color: root.muted
                        font.family: root.fontFamily
                        font.pixelSize: root.fontPixelSize
                    }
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
                            Label {
                                Layout.fillWidth: true
                                text: accents.displayText
                                textFormat: Text.PlainText
                                color: root.foreground
                                font: accents.font
                            }
                        }
                        rightPadding: 22
                        leftPadding: 8

                        indicator: Text {
                            x: accents.width - width - 8
                            y: (accents.height - height) / 2
                            text: "▾"
                            textFormat: Text.PlainText
                            color: root.foreground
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
                                Label {
                                    Layout.fillWidth: true
                                    text: swatchOption.modelData.name
                                    textFormat: Text.PlainText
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

                    delegate: ItemDelegate {
                        id: row
                        required property var modelData
                        width: themes.width - 5
                        height: root.themeRowHeight
                        leftPadding: 8
                        rightPadding: 8
                        topPadding: 0
                        bottomPadding: 0
                        hoverEnabled: true
                        highlighted: !!root.selected && root.selected.key === modelData.key
                        Accessible.name: modelData.installed ? qsTr("%1, installed").arg(modelData.name)
                                                             : modelData.name
                        onClicked: { root.selectedKey = modelData.key; themes.forceActiveFocus() }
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
                            Label {
                                Layout.fillWidth: true
                                text: row.modelData.name
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.family: root.fontFamily
                                font.pixelSize: root.fontPixelSize
                                color: row.highlighted ? root.accent : root.foreground
                            }
                            Label {
                                objectName: "installed-mark-" + row.modelData.key
                                visible: !!row.modelData.installed
                                text: "✓"
                                textFormat: Text.PlainText
                                font.family: root.fontFamily
                                font.pixelSize: root.fontPixelSize
                                color: root.accent
                                Accessible.ignored: true
                            }
                            Item {
                                Layout.preferredWidth: 28
                                Layout.fillHeight: true
                                FavoriteButton {
                                    objectName: "row-favorite-" + row.modelData.slug
                                    anchors.fill: parent
                                    themeSlug: row.modelData.slug
                                    framed: false
                                    focusPolicy: Qt.NoFocus
                                    visible: row.highlighted || row.hovered || hovered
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
                Label {
                    objectName: "preview-title"
                    Layout.fillWidth: true
                    text: root.selected ? root.selected.name
                          : root.themeFilter === "favorites" && !root.query ? qsTr("No favorites yet")
                          : qsTr("No matching themes")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 16
                    font.bold: true
                }
                Label {
                    text: !root.selected ? "" : root.isCurrentTheme ? qsTr("Current theme")
                          : root.selected.installed ? qsTr("Installed") : qsTr("Community")
                    textFormat: Text.PlainText
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: root.fontPixelSize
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
                Label {
                    anchors.centerIn: parent
                    visible: root.selected !== null && previewImage.status !== Image.Ready
                    text: (root.gallery && root.gallery.previewLoading) || previewImage.status === Image.Loading
                          ? qsTr("Loading preview…")
                          : qsTr("Preview unavailable")
                    textFormat: Text.PlainText
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: root.fontPixelSize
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
                Label {
                    objectName: "status-label"
                    Layout.fillWidth: true
                    text: root.gallery
                          ? (root.gallery.status || (root.gallery.refreshing ? qsTr("Checking the official gallery…") : ""))
                          : ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: root.fontPixelSize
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
                        Text {
                            anchors.centerIn: parent
                            text: "✓"
                            textFormat: Text.PlainText
                            visible: solidBackground.checked
                            color: solidBackground.enabled ? root.accent : root.muted
                            font.pixelSize: 11
                        }
                    }
                    contentItem: Text {
                        leftPadding: solidBackground.indicator.width + solidBackground.spacing
                        text: solidBackground.text
                        textFormat: Text.PlainText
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
