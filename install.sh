#!/usr/bin/env bash
set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_COMMAND="$SOURCE_DIR/bin/default-apps"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/share/macos-default-apps}"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
MARKER="$INSTALL_DIR/.macos-default-apps-install"
MARKER_VALUE='managed by macos-default-apps'

die() { printf 'macos-default-apps: %s\n' "$*" >&2; exit 1; }
exists() { [[ -e "$1" || -L "$1" ]]; }
owned() {
    [[ -d "$INSTALL_DIR" && ! -L "$INSTALL_DIR" && -f "$MARKER" && ! -L "$MARKER" ]] \
        && [[ "$(<"$MARKER")" == "$MARKER_VALUE" ]]
}

[[ "$INSTALL_DIR" == /* ]] || die 'INSTALL_DIR must be an absolute path'
[[ "$BIN_DIR" == /* ]] || die 'BIN_DIR must be an absolute path'
[[ -f "$SOURCE_COMMAND" && ! -L "$SOURCE_COMMAND" && -r "$SOURCE_COMMAND" && -x "$SOURCE_COMMAND" ]] \
    || die "source command is missing, unreadable, non-executable, or not a regular file: $SOURCE_COMMAND"

if exists "$INSTALL_DIR"; then
    owned || die "refusing to replace foreign install directory: $INSTALL_DIR"
    if exists "$INSTALL_DIR/default-apps" \
        && [[ ! -f "$INSTALL_DIR/default-apps" || -L "$INSTALL_DIR/default-apps" ]]; then
        die "refusing to replace unexpected managed path: $INSTALL_DIR/default-apps"
    fi
fi

if exists "$BIN_DIR" && [[ ! -d "$BIN_DIR" ]]; then
    die "command path exists but is not a directory: $BIN_DIR"
fi

link="$BIN_DIR/default-apps"
if exists "$link" \
    && [[ ! -L "$link" || "$(readlink "$link")" != "$INSTALL_DIR/default-apps" ]]; then
    die "refusing to replace existing command: $link"
fi

install_parent="$(dirname "$INSTALL_DIR")"
install_parent_existed=0
bin_dir_existed=0
[[ -d "$install_parent" ]] && install_parent_existed=1
[[ -d "$BIN_DIR" ]] && bin_dir_existed=1
mkdir -p "$install_parent" "$BIN_DIR"

stage_dir=""
backup_dir=""
install_dir_created=0
command_installed=0
marker_installed=0
link_created=0

remove_stage() {
    [[ -n "$stage_dir" && -d "$stage_dir" && ! -L "$stage_dir" ]] || return 0
    rm -f "$stage_dir/default-apps" "$stage_dir/marker"
    rmdir "$stage_dir" 2>/dev/null || true
}

rollback() {
    local status=$?
    local restore_failed=0
    trap - EXIT
    set +e

    if ((link_created)) \
        && [[ -L "$link" && "$(readlink "$link")" == "$INSTALL_DIR/default-apps" ]]; then
        rm -f "$link"
    fi

    ((marker_installed)) && rm -f "$MARKER"
    ((command_installed)) && rm -f "$INSTALL_DIR/default-apps"

    if [[ -n "$backup_dir" && -d "$backup_dir" ]]; then
        if [[ -f "$backup_dir/default-apps" ]]; then
            mv "$backup_dir/default-apps" "$INSTALL_DIR/default-apps" || restore_failed=1
        fi
        if [[ -f "$backup_dir/marker" ]]; then
            mv "$backup_dir/marker" "$MARKER" || restore_failed=1
        fi
        if ((restore_failed == 0)); then
            rmdir "$backup_dir" 2>/dev/null || true
            backup_dir=""
        else
            printf 'macos-default-apps: rollback backup preserved at %s\n' "$backup_dir" >&2
        fi
    fi

    remove_stage
    if ((install_dir_created)); then
        rmdir "$INSTALL_DIR" 2>/dev/null || true
    fi
    if ((bin_dir_existed == 0)); then
        rmdir "$BIN_DIR" 2>/dev/null || true
    fi
    if ((install_parent_existed == 0)); then
        rmdir "$install_parent" 2>/dev/null || true
    fi
    exit "$status"
}
trap rollback EXIT

stage_dir="$(mktemp -d "$install_parent/.macos-default-apps-stage.XXXXXX")"
install -m 0755 "$SOURCE_COMMAND" "$stage_dir/default-apps"
printf '%s\n' "$MARKER_VALUE" >"$stage_dir/marker"
chmod 0644 "$stage_dir/marker"

if exists "$INSTALL_DIR"; then
    backup_dir="$(mktemp -d "$install_parent/.macos-default-apps-backup.XXXXXX")"
    if exists "$INSTALL_DIR/default-apps"; then
        mv "$INSTALL_DIR/default-apps" "$backup_dir/default-apps"
    fi
    mv "$MARKER" "$backup_dir/marker"
else
    mkdir "$INSTALL_DIR"
    install_dir_created=1
fi

command_installed=1
mv "$stage_dir/default-apps" "$INSTALL_DIR/default-apps"
marker_installed=1
mv "$stage_dir/marker" "$MARKER"
rmdir "$stage_dir"
stage_dir=""

if [[ ! -L "$link" ]]; then
    link_created=1
    ln -s "$INSTALL_DIR/default-apps" "$link"
fi

# The replacement is now complete. Backups contain only paths that this
# installer proved it owned; cleanup cannot invalidate the committed install.
trap - EXIT
if [[ -n "$backup_dir" ]]; then
    rm -f "$backup_dir/default-apps" "$backup_dir/marker"
    if ! rmdir "$backup_dir" 2>/dev/null; then
        printf 'macos-default-apps: replacement backup preserved at %s\n' "$backup_dir" >&2
    fi
fi

printf 'Installed default-apps in %s\n' "$BIN_DIR"
