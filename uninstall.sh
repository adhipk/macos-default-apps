#!/usr/bin/env bash
set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/share/macos-default-apps}"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
MARKER="$INSTALL_DIR/.macos-default-apps-install"
MARKER_VALUE='managed by macos-default-apps'

exists() { [[ -e "$1" || -L "$1" ]]; }
owned() {
    [[ -d "$INSTALL_DIR" && ! -L "$INSTALL_DIR" && -f "$MARKER" && ! -L "$MARKER" ]] \
        && [[ "$(<"$MARKER")" == "$MARKER_VALUE" ]]
}

if [[ "$INSTALL_DIR" != /* || "$BIN_DIR" != /* ]]; then
    printf '%s\n' 'macos-default-apps: INSTALL_DIR and BIN_DIR must be absolute paths' >&2
    exit 1
fi

if exists "$INSTALL_DIR" && ! owned; then
    printf 'macos-default-apps: refusing to remove foreign install directory: %s\n' "$INSTALL_DIR" >&2
    exit 1
fi

link="$BIN_DIR/default-apps"
if [[ -L "$link" && "$(readlink "$link")" == "$INSTALL_DIR/default-apps" ]]; then
    rm "$link"
fi

if owned; then
    rm -f "$INSTALL_DIR/default-apps" "$MARKER"
    if ! rmdir "$INSTALL_DIR" 2>/dev/null; then
        printf 'Preserved non-project files in %s\n' "$INSTALL_DIR"
    fi
fi

printf 'Removed macos-default-apps managed files\n'
