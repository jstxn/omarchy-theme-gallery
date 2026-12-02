#!/usr/bin/env bash
set -euo pipefail

profile_root=$1
omarchy=$2
slug=$3
repo=$4
solid_path=$5
png=$6

config="$profile_root/.config/omarchy"
current="$profile_root/.local/state/omarchy/current"
theme="$config/themes/$slug"
marker="$theme/.git/theme-gallery-no-wallpapers"
active_slug() { cat "$current/theme.name" 2>/dev/null || true; }
active_background() { readlink -f "$current/background" 2>/dev/null || true; }
theme_git() { git -c core.hooksPath=/dev/null "$@"; }

if [[ -n $png ]]; then
    mkdir -p -- "$config"
    stage=$(mktemp -d "$config/.theme-gallery.XXXXXX")
    trap 'rm -rf -- "$stage"' EXIT
    printf '%s' "$png" | base64 --decode > "$stage/solid.png"

    if [[ -n $repo ]]; then
        theme_git clone --depth=1 --filter=blob:none --no-checkout -- "$repo" "$stage/theme"
        printf '/*\n!/backgrounds/\n' | theme_git -C "$stage/theme" sparse-checkout set --no-cone --stdin
        theme_git -C "$stage/theme" checkout --quiet
        touch "$stage/theme/.git/theme-gallery-no-wallpapers"
        mkdir -p -- "$config/themes"
        mv -T --update=none-fail -- "$stage/theme" "$theme"
    fi

    if [[ $(active_slug) != "$slug" ]]; then
        OMARCHY_THEME_SKIP_BACKGROUND=1 "$omarchy" theme set "$slug"
    fi
    if [[ $(active_slug) != "$slug" ]]; then
        echo 'The active theme changed before its background could be set.' >&2
        exit 1
    fi
    mkdir -p -- "${solid_path%/*}"
    mv -T -- "$stage/solid.png" "$solid_path"
    "$omarchy" theme bg set "$solid_path"
else
    restage=false
    if [[ -f $marker ]]; then
        theme_git -C "$theme" sparse-checkout disable
        restage=true
    fi

    if $restage || [[ $(active_slug) != "$slug" ]]; then
        "$omarchy" theme set "$slug"
    fi
    if $restage; then
        rm -- "$marker"
    fi
    if [[ -f $solid_path && $(active_background) == "$(realpath "$solid_path")" ]]; then
        if [[ $(active_slug) != "$slug" ]]; then
            echo 'The active theme changed before its background could be restored.' >&2
            exit 1
        fi
        "$omarchy" theme bg next
        if [[ $(active_background) == "$(realpath "$solid_path")" ]]; then
            echo 'This theme has no other background to restore.' >&2
            exit 1
        fi
    fi
    rm -f -- "$solid_path"
fi
