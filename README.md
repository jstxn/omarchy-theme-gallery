# Theme Gallery for Omarchy

Browse your installed Omarchy themes and the [community gallery](https://omarchy.org/themes/) from a fast, keyboard-first overlay. Preview themes, filter by accent color or favorites, optionally use a solid background wallpaper, and press Enter to apply or install.

![Theme Gallery main view showing Tokyo Night preview, hex swatches, and shortcuts footer](preview.png)

Runs directly inside `omarchy-shell` with zero compilation and follows your active Omarchy theme and window rounding live.

**Requirements:** Omarchy 4.5 (tested on 4.5.0). The helper uses `python3`, `curl`, `git` and `bash`, which every Omarchy install already has. No other dependencies.

## Quick start

1. Install and enable the plugin:

```sh
omarchy plugin add https://github.com/jstxn/omarchy-theme-gallery.git --enable
```

2. Open it right away (your existing **Appearance → Theme** picker is left untouched):

```sh
omarchy-shell jstxn.theme-gallery toggle
```

## Add to the Omarchy menu (optional)

Pick whichever fits your workflow—you can switch or revert anytime:

**Keep the stock picker and add "Theme Gallery" beside it:**

```sh
~/.config/omarchy/plugins/jstxn.theme-gallery/bin/setup-menu --add-menu-item
```

**Replace Super + Space → Appearance → Theme:**

```sh
~/.config/omarchy/plugins/jstxn.theme-gallery/bin/setup-menu --replace-theme-picker
```

**Restore the built-in Theme picker:**

```sh
~/.config/omarchy/plugins/jstxn.theme-gallery/bin/setup-menu --restore
```

<details>
<summary>Custom keybinding or manual menu setup</summary>

**Hyprland shortcut** — Add to `~/.config/hypr/bindings.lua` and run `hyprctl reload`:

```lua
o.bind("SUPER + SHIFT + T", "Theme Gallery", "omarchy-shell jstxn.theme-gallery toggle")
```

**Manual `omarchy-menu.jsonc`** — Merge into `~/.config/omarchy/extensions/omarchy-menu.jsonc` and run `omarchy menu refresh`:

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

Use `"appearance.theme"` with `"label": "Theme"`, `"description": "Theme Gallery"`, and `"aliases": ["theme", "themes", "theme gallery", "gallery"]` instead to replace the stock picker and keep it as the #1 result when searching `theme`.

</details>

## Features

### Filter by accent color

Pick any color family (including **Neutral** for monochrome palettes) and inspect exact accent and background hex values before installing.

![Filtering themes by accent color family with swatch dropdown open over Everforest preview](docs/screenshot-accent.png)

### Favorites, solid backgrounds, and live theming

Star themes with **F** to keep a personal shortlist, toggle **Solid background** (**B**) to use a theme's background color as wallpaper (skipping wallpaper downloads on community installs), and watch the overlay adapt to your active Omarchy theme automatically.

![Favorites filter with Solid background checked on a warm Ristretto theme](docs/screenshot-solid.png)

### Light and dark mode themes

Pick one theme for light mode (**L**) and one for dark mode (**D**), then switch between them from anywhere:

```sh
omarchy-shell jstxn.theme-gallery mode toggle   # or: mode light, mode dark
```

`toggle` flips to the other saved theme. If neither is active, it switches away from the current theme's brightness. A theme keeps its solid background when you switch to it. Switching only applies installed themes: install a theme from the gallery before you switch to it. Bind the command to a key like the shortcut above.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| `↑` `↓` `←` `→` | Move through the theme list |
| `PgUp` `PgDn` | Move a screenful of themes at a time |
| `Home` `End` | Jump to the first or last theme |
| `Tab` | Switch between the **All**, **Installed**, and **Favorites** tabs |
| `Enter` / `Space` | Apply an installed theme, or install and apply a community theme |
| `F` | Star / unstar the highlighted theme |
| `B` | Toggle **Solid background** |
| `L` | Set / unset the highlighted theme as your **Light mode** theme |
| `D` | Set / unset the highlighted theme as your **Dark mode** theme |
| `Ctrl+F` | Search by name or slug |
| `Ctrl+R` | Refresh the community gallery |
| `Esc` | Close dropdown, clear search, or dismiss |

## Update or remove

When a newer version is on GitHub, an accent-colored refresh icon appears at the top right of the gallery, next to **Refresh**. It opens Omarchy's updater in a terminal, which shows the changes and asks before applying them, then restarts the shell so the new version loads. From a terminal:

```sh
omarchy plugin update jstxn.theme-gallery
omarchy plugin remove jstxn.theme-gallery
```

## Validate and test

```sh
omarchy plugin validate .
./bin/test
```

[MIT license](LICENSE)
