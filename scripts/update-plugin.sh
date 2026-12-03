#!/usr/bin/env bash
# Update this plugin with Omarchy's own updater, which shows the changes and asks first.
# Restart the shell only when the code changed: it keeps running keepLoaded plugins' old QML until then.
set -euo pipefail

id=$1
dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

before=$(git -C "$dir" rev-parse HEAD)
omarchy plugin update "$id"
if [[ $(git -C "$dir" rev-parse HEAD) != "$before" ]]; then
    echo "Restarting the Omarchy shell to load the update..."
    omarchy-restart-shell
fi
