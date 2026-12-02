.pragma library

// Shared UI model logic for Theme Gallery. Kept pure so both GalleryView.qml
// and the automated test suite exercise the exact same filtering, selection,
// and scroll-anchor rules.

var ACCENT_OPTIONS = [
    { key: "all",     name: "All",     swatch: "transparent" },
    { key: "red",     name: "Red",     swatch: "#D85D63" },
    { key: "orange",  name: "Orange",  swatch: "#DF874D" },
    { key: "yellow",  name: "Yellow",  swatch: "#D9BE56" },
    { key: "green",   name: "Green",   swatch: "#78AF70" },
    { key: "teal",    name: "Teal",    swatch: "#65AEAA" },
    { key: "blue",    name: "Blue",    swatch: "#689BDA" },
    { key: "purple",  name: "Purple",  swatch: "#9B81CB" },
    { key: "pink",    name: "Pink",    swatch: "#DA86AF" },
    { key: "neutral", name: "Neutral", swatch: "#9A9A9A" }
];

function isFavorite(favorites, slug) {
    if (!favorites || !slug)
        return false;
    return favorites.indexOf(slug) !== -1;
}

function paletteFor(themePalettes, item) {
    if (!themePalettes || !item || !item.key)
        return {};
    return themePalettes[item.key] || {};
}

function filterEntries(entries, themeFilter, accentFilter, query, favorites, themePalettes) {
    if (!entries || !entries.length)
        return [];
    var q = String(query || "").trim().toLowerCase();
    var favs = [];
    var rest = [];
    for (var i = 0; i < entries.length; i++) {
        var item = entries[i];
        if (!item)
            continue;
        var fav = isFavorite(favorites, item.slug);
        if (themeFilter === "installed" && !item.installed)
            continue;
        if (themeFilter === "favorites" && !fav)
            continue;
        if (accentFilter !== "all" && paletteFor(themePalettes, item).family !== accentFilter)
            continue;
        if (q.length > 0) {
            var name = String(item.name || "").toLowerCase();
            var slug = String(item.slug || "").toLowerCase();
            if (name.indexOf(q) === -1 && slug.indexOf(q) === -1)
                continue;
        }
        if (fav)
            favs.push(item);
        else
            rest.push(item);
    }
    return favs.concat(rest);
}

function findSelected(matches, selectedKey) {
    if (!matches || !matches.length)
        return null;
    if (selectedKey) {
        for (var i = 0; i < matches.length; i++) {
            if (matches[i].key === selectedKey)
                return matches[i];
        }
    }
    return matches[0];
}

function indexOfKey(matches, key) {
    if (!matches || !key)
        return -1;
    for (var i = 0; i < matches.length; i++) {
        if (matches[i].key === key)
            return i;
    }
    return -1;
}

function computeRestoredOffset(matches, saved, rowHeight, contentHeight, viewportHeight) {
    if (!saved || !saved.key)
        return -1;
    var anchor = indexOfKey(matches, saved.key);
    var offset = anchor < 0
        ? saved.offset
        : anchor * rowHeight + (saved.offset % rowHeight);
    var maxOffset = Math.max(0, contentHeight - viewportHeight);
    return Math.min(offset, maxOffset);
}
