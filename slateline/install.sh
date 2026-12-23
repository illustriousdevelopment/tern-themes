#!/usr/bin/env bash
# Install (default) or remove the Slateline theme for Tern.
#
#   ./install.sh            link the palette, the chrome plugin and the powerline widgets,
#                           select the theme and place the widgets in the widget bar
#   ./install.sh uninstall  unlink them and put the dark theme and widget bar back as they were
#
# Nothing is copied: Tern loads the files from this checkout, so `git pull` updates the theme.
# The only file changed outside this checkout is Tern's settings.json (keys `theme_dark` and
# `widgets`); their previous values are kept in .install-state.json beside this script.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
state="$here/.install-state.json"

if [[ -n "${TERN_CONFIG_DIR:-}" ]]; then
    config="$TERN_CONFIG_DIR"
elif [[ "$(uname)" == Darwin ]]; then
    config="$HOME/Library/Application Support/Tern"
else
    config="${XDG_CONFIG_HOME:-$HOME/.config}/tern"
fi
settings="$config/settings.json"
# omp reads its own themes folder; linking there too lets omp use the palette outside Tern.
omp_themes="${PI_CODING_AGENT_DIR:-$HOME/.omp/agent}/themes"

command -v tern > /dev/null || { echo "tern is not on PATH" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is needed to edit settings.json" >&2; exit 1; }

edit_settings() {
    python3 - "$1" "$settings" "$state" <<'PY'
import json, os, sys

mode, settings_path, state_path = sys.argv[1:]
WIDGETS = [f"powerline/{name}" for name in ("music", "kube", "cpu", "date", "clock", "host")]
# Tern's default bar, used when settings.json has no `widgets` yet.
DEFAULT_BAR = [{"id": name} for name in ("cwd", "git", "run", "spacer", "lines", "size")]

settings = {}
if os.path.exists(settings_path):
    with open(settings_path) as f:
        settings = json.load(f)

if mode == "install":
    if not os.path.exists(state_path):
        previous = {key: settings[key] for key in ("theme_dark", "widgets") if key in settings}
        with open(state_path, "w") as f:
            json.dump(previous, f, indent=2)
    settings["theme_dark"] = "slateline"
    bar = settings.get("widgets") or DEFAULT_BAR
    placed = {widget.get("id") for widget in bar}
    settings["widgets"] = bar + [{"id": name} for name in WIDGETS if name not in placed]
else:
    previous = {}
    if os.path.exists(state_path):
        with open(state_path) as f:
            previous = json.load(f)
        os.remove(state_path)
    for key in ("theme_dark", "widgets"):
        if key in previous:
            settings[key] = previous[key]
        else:
            settings.pop(key, None)

os.makedirs(os.path.dirname(settings_path), exist_ok=True)
with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
PY
}

# Remove a theme link only when it is the one install made, never a file of your own.
drop_link() {
    [[ -L "$1" && "$(readlink "$1")" == "$here/theme/slateline.json" ]] && rm -f "$1"
    return 0
}

reload_hint() {
    echo "Open windows: run \"Reload settings\", then \"Reload plugins\", from the command palette (or restart Tern)."
}

case "${1:-install}" in
install)
    mkdir -p "$config/themes"
    ln -sfn "$here/theme/slateline.json" "$config/themes/slateline.json"
    [[ -d "$(dirname "$omp_themes")" ]] && mkdir -p "$omp_themes" \
        && ln -sfn "$here/theme/slateline.json" "$omp_themes/slateline.json"
    tern plugin link "$here/plugin"
    tern plugin link "$here/../powerline"
    edit_settings install
    echo "Slateline installed."
    reload_hint
    ;;
uninstall)
    tern plugin unlink slateline || true
    tern plugin unlink powerline || true
    drop_link "$config/themes/slateline.json"
    drop_link "$omp_themes/slateline.json"
    edit_settings uninstall
    echo "Slateline removed; dark theme and widget bar restored."
    reload_hint
    ;;
*)
    echo "usage: $0 [install|uninstall]" >&2
    exit 2
    ;;
esac
