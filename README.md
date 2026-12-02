# Theme Gallery for Omarchy

![Theme Gallery with the Juniper theme highlighted, a star beside it, and a preview on the right](docs/screenshot.png)

A keyboard-first Omarchy shell overlay plugin for browsing your installed themes and the [Omarchy community gallery](https://omarchy.org/themes/). Preview themes, filter by accent color family or favorites, toggle a solid background wallpaper, and press Enter to apply or install through Omarchy.

The plugin runs directly inside `omarchy-shell` with zero compilation, follows your active Omarchy theme and window rounding live, caches previews and palettes locally, and saves favorites under `~/.config/omarchy-theme-gallery/`.

## Install

```sh
omarchy plugin add https://github.com/jstxn/omarchy-theme-gallery.git --enable
```

Update later with:

```sh
omarchy plugin update jstxn.theme-gallery
```

Installing leaves Omarchy's built-in **Appearance → Theme** picker untouched until you choose how you want to open Theme Gallery.

## Ways to open it

### 1. Summon directly (no config changes)

```sh
omarchy-shell shell summon jstxn.theme-gallery '{}'
# or via the plugin's IPC target:
omarchy-shell jstxn.theme-gallery toggle
```

### 2. Add it *alongside* the built-in Theme picker

Adds **Appearance → Theme Gallery** without replacing **Appearance → Theme**:

```sh
~/.config/omarchy/plugins/jstxn.theme-gallery/bin/setup-menu --add-menu-item
```

Or merge this into `~/.config/omarchy/extensions/omarchy-menu.jsonc` manually and run `omarchy menu refresh`:

```json
{
  "appearance.theme-gallery": {
    "icon": "󰸌",
    "label": "Theme Gallery",
    "aliases": ["theme gallery", "gallery"],
    "action": "omarchy-shell shell summon jstxn.theme-gallery '{}'"
  }
}
```

### 3. Bind your own keybinding

Add a binding to `~/.config/hypr/bindings.lua` and run `hyprctl reload`:

```lua
o.bind("SUPER + SHIFT + T", "Theme Gallery", "omarchy-shell jstxn.theme-gallery toggle")
```

### 4. Replace **Appearance → Theme** (optional)

When you're ready to make Theme Gallery your default picker under **Super + Space → Appearance → Theme**:

```sh
~/.config/omarchy/plugins/jstxn.theme-gallery/bin/setup-menu --replace-theme-picker
```

Or merge into `~/.config/omarchy/extensions/omarchy-menu.jsonc` and run `omarchy menu refresh`:

```json
{
  "appearance.theme": {
    "action": "omarchy-shell shell summon jstxn.theme-gallery '{}'"
  }
}
```

To revert back to Omarchy's stock theme picker at any time:

```sh
~/.config/omarchy/plugins/jstxn.theme-gallery/bin/setup-menu --restore
```

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| ↑ ↓ ← → | Move through the theme list |
| Enter or Space | Install and apply the highlighted theme, or apply a theme already installed |
| F | Toggle the star while the theme list has focus |
| B | Toggle **Solid background** while the theme list has focus |
| Ctrl+F | Search |
| Ctrl+R | Refresh the gallery |
| Esc | Close dropdown, clear search, or dismiss the overlay |

## Features

- **Accent color filter** — Filters by color family, including **Neutral** for gray, black, and white accents. Opening the dropdown starts background lookups for public gallery palettes; **All** includes themes without palette data.
- **Solid background** — Uses the theme's background color as a solid wallpaper (and skips downloading theme wallpapers during community installs), restoring normal wallpapers when turned back off.
- **Favorites** — Star any theme with **F** or by clicking the star beside the preview or row.

## Validate and test

```sh
omarchy plugin validate .
./bin/test
```

[MIT license](LICENSE)
