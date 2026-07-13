#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMAND="$ROOT/bin/default-apps"
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/macos-default-apps.XXXXXX")"
TEMP_DIR="$(cd "$TEMP_DIR" && pwd -P)"
FAKE_BIN="$TEMP_DIR/bin"
DUTI_LOG="$TEMP_DIR/duti.log"
OSASCRIPT_LOG="$TEMP_DIR/osascript.log"
PASSED=0
FAILED=0

cleanup() { rm -rf "$TEMP_DIR"; }
trap cleanup EXIT
pass() { printf 'ok - %s\n' "$1"; PASSED=$((PASSED + 1)); }
fail() { printf 'not ok - %s\n' "$1"; FAILED=$((FAILED + 1)); }

mkdir -p "$FAKE_BIN"
cat >"$FAKE_BIN/duti" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$DUTI_LOG"
EOF
cat >"$FAKE_BIN/osascript" <<'EOF'
#!/usr/bin/env bash
if [[ -n "${OSASCRIPT_LOG:-}" ]]; then
    printf '%s\n' "$*" >"$OSASCRIPT_LOG"
fi
printf '%s\n' '/Applications/Test Browser.app'
EOF
cat >"$FAKE_BIN/plutil" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'com.example.TestEditor'
EOF
chmod +x "$FAKE_BIN/duti" "$FAKE_BIN/osascript" "$FAKE_BIN/plutil"

run_command() {
    HOME="$TEMP_DIR/home" \
        DUTI_LOG="$DUTI_LOG" \
        OSASCRIPT_LOG="$OSASCRIPT_LOG" \
        PATH="$FAKE_BIN:/usr/bin:/bin" \
        DEFAULT_APPS_DUTI_BIN="$FAKE_BIN/duti" \
        DEFAULT_APPS_OSASCRIPT_BIN="$FAKE_BIN/osascript" \
        DEFAULT_APPS_PLUTIL_BIN="$FAKE_BIN/plutil" \
        "$COMMAND" "$@"
}

help="$(run_command --help)"
printf '%s\n' "$help" >"$TEMP_DIR/help.out"
if cmp -s "$ROOT/tests/fixtures/help.txt" "$TEMP_DIR/help.out" \
    && [[ "$(run_command help)" == "$help" ]] \
    && [[ "$(run_command -h)" == "$help" ]]; then
    pass 'help preserves the original observable text for every help entrypoint'
else
    fail 'help preserves the original observable text for every help entrypoint'
fi

list="$(run_command list)"
if [[ "$list" == *'Browser (https)'* && "$list" == *'Test Browser'* && "$list" == *'Markdown (.md)'* ]]; then
    pass 'list resolves URL and extension handlers'
else
    fail 'list resolves URL and extension handlers'
fi

: >"$DUTI_LOG"
if run_command set .md md.obsidian >/dev/null \
    && [[ "$(<"$DUTI_LOG")" == '-s md.obsidian .md all' ]]; then
    pass 'set forwards extension defaults to duti'
else
    fail 'set forwards extension defaults to duti'
fi

: >"$DUTI_LOG"
if run_command set https: com.apple.Safari >/dev/null \
    && [[ "$(<"$DUTI_LOG")" == '-s com.apple.Safari https' ]]; then
    pass 'set forwards URL schemes without the colon'
else
    fail 'set forwards URL schemes without the colon'
fi

mkdir -p "$TEMP_DIR/Test Editor.app/Contents"
: >"$DUTI_LOG"
if run_command set .txt "$TEMP_DIR/Test Editor.app" >/dev/null \
    && [[ "$(<"$DUTI_LOG")" == '-s com.example.TestEditor .txt all' ]]; then
    pass 'application paths resolve through plutil'
else
    fail 'application paths resolve through plutil'
fi

: >"$DUTI_LOG"
if ! run_command set '1bad:' com.example.Bad >/dev/null 2>&1 \
    && [[ ! -s "$DUTI_LOG" ]]; then
    pass 'invalid URL schemes fail before changing defaults'
else
    fail 'invalid URL schemes fail before changing defaults'
fi

: >"$DUTI_LOG"
if ! run_command set 'https:extra' com.example.Bad >/dev/null 2>&1 \
    && ! run_command set 'https://example.com' com.example.Bad >/dev/null 2>&1 \
    && [[ ! -s "$DUTI_LOG" ]]; then
    pass 'URL schemes require one terminal colon'
else
    fail 'URL schemes require one terminal colon'
fi

DOTTED_DIR="$TEMP_DIR/dotted-path"
mkdir -p "$DOTTED_DIR"
printf 'content\n' >"$DOTTED_DIR/release.v1.md"
: >"$OSASCRIPT_LOG"
dotted_output="$(cd "$DOTTED_DIR" && run_command release.v1.md)"
if [[ "$dotted_output" == release.v1.md* ]] \
    && [[ "$(<"$OSASCRIPT_LOG")" == *"-- file $DOTTED_DIR/release.v1.md" ]]; then
    pass 'existing dotted names are inspected as files'
else
    fail 'existing dotted names are inspected as files'
fi

TEST_HOME="$TEMP_DIR/install-home"
TEST_INSTALL="$TEST_HOME/share/macos-default-apps"
TEST_BIN="$TEST_HOME/bin"
if HOME="$TEST_HOME" INSTALL_DIR="$TEST_INSTALL" BIN_DIR="$TEST_BIN" "$ROOT/install.sh" >/dev/null; then
    printf 'keep\n' >"$TEST_INSTALL/user-note"
else
    fail 'initial lifecycle installation succeeds'
fi

if HOME="$TEST_HOME" INSTALL_DIR="$TEST_INSTALL" BIN_DIR="$TEST_BIN" "$ROOT/install.sh" >/dev/null \
    && [[ "$(readlink "$TEST_BIN/default-apps")" == "$TEST_INSTALL/default-apps" ]] \
    && cmp -s "$ROOT/bin/default-apps" "$TEST_INSTALL/default-apps" \
    && [[ "$(<"$TEST_INSTALL/user-note")" == keep ]]; then
    pass 'owned replacement is idempotent and preserves non-project files'
else
    fail 'owned replacement is idempotent and preserves non-project files'
fi

if HOME="$TEST_HOME" INSTALL_DIR="$TEST_INSTALL" BIN_DIR="$TEST_BIN" "$ROOT/uninstall.sh" >/dev/null \
    && [[ ! -e "$TEST_BIN/default-apps" && ! -e "$TEST_INSTALL/default-apps" ]] \
    && [[ -f "$TEST_INSTALL/user-note" ]]; then
    pass 'uninstaller removes owned paths and preserves user files'
else
    fail 'uninstaller removes owned paths and preserves user files'
fi

COLLISION_HOME="$TEMP_DIR/collision-home"
COLLISION_INSTALL="$COLLISION_HOME/share/macos-default-apps"
COLLISION_BIN="$COLLISION_HOME/bin"
mkdir -p "$COLLISION_BIN"
printf 'foreign\n' >"$COLLISION_BIN/default-apps"
if ! HOME="$COLLISION_HOME" INSTALL_DIR="$COLLISION_INSTALL" BIN_DIR="$COLLISION_BIN" \
    "$ROOT/install.sh" >/dev/null 2>&1 \
    && [[ "$(<"$COLLISION_BIN/default-apps")" == foreign ]] \
    && [[ ! -e "$COLLISION_INSTALL" ]]; then
    pass 'installer refuses command collisions without changing state'
else
    fail 'installer refuses command collisions without changing state'
fi

FOREIGN_HOME="$TEMP_DIR/foreign-home"
FOREIGN_INSTALL="$FOREIGN_HOME/share/macos-default-apps"
FOREIGN_BIN="$FOREIGN_HOME/bin"
mkdir -p "$FOREIGN_INSTALL" "$FOREIGN_BIN"
printf 'foreign data\n' >"$FOREIGN_INSTALL/user-file"
ln -s "$FOREIGN_INSTALL/default-apps" "$FOREIGN_BIN/default-apps"
if ! HOME="$FOREIGN_HOME" INSTALL_DIR="$FOREIGN_INSTALL" BIN_DIR="$FOREIGN_BIN" \
    "$ROOT/install.sh" >/dev/null 2>&1 \
    && [[ "$(<"$FOREIGN_INSTALL/user-file")" == 'foreign data' ]] \
    && [[ -L "$FOREIGN_BIN/default-apps" ]]; then
    pass 'installer refuses a foreign install directory without changing it'
else
    fail 'installer refuses a foreign install directory without changing it'
fi

if ! HOME="$FOREIGN_HOME" INSTALL_DIR="$FOREIGN_INSTALL" BIN_DIR="$FOREIGN_BIN" \
    "$ROOT/uninstall.sh" >/dev/null 2>&1 \
    && [[ "$(<"$FOREIGN_INSTALL/user-file")" == 'foreign data' ]] \
    && [[ -L "$FOREIGN_BIN/default-apps" ]]; then
    pass 'uninstaller refuses a foreign install directory before removing links'
else
    fail 'uninstaller refuses a foreign install directory before removing links'
fi

SOURCE_HOME="$TEMP_DIR/source-preflight-home"
BROKEN_SOURCE="$TEMP_DIR/broken-source"
mkdir -p "$BROKEN_SOURCE"
cp "$ROOT/install.sh" "$BROKEN_SOURCE/install.sh"
chmod +x "$BROKEN_SOURCE/install.sh"
if ! HOME="$SOURCE_HOME" \
    INSTALL_DIR="$SOURCE_HOME/share/macos-default-apps" BIN_DIR="$SOURCE_HOME/bin" \
    "$BROKEN_SOURCE/install.sh" >"$TEMP_DIR/source-preflight.out" 2>&1 \
    && grep -q 'source command is missing' "$TEMP_DIR/source-preflight.out" \
    && [[ ! -e "$SOURCE_HOME/share" && ! -e "$SOURCE_HOME/bin" ]]; then
    pass 'source preflight fails before destination mutation'
else
    fail 'source preflight fails before destination mutation'
fi

RELATIVE_HOME="$TEMP_DIR/relative-home"
ABS_INSTALL="$RELATIVE_HOME/absolute-install"
ABS_BIN="$RELATIVE_HOME/absolute-bin"
mkdir -p "$RELATIVE_HOME"
if ! (cd "$RELATIVE_HOME" && HOME="$RELATIVE_HOME" \
    INSTALL_DIR=relative-install BIN_DIR="$ABS_BIN" "$ROOT/install.sh" >/dev/null 2>&1) \
    && [[ ! -e "$RELATIVE_HOME/relative-install" && ! -e "$ABS_BIN" ]]; then
    pass 'installer independently rejects relative INSTALL_DIR'
else
    fail 'installer independently rejects relative INSTALL_DIR'
fi

if ! (cd "$RELATIVE_HOME" && HOME="$RELATIVE_HOME" \
    INSTALL_DIR="$ABS_INSTALL" BIN_DIR=relative-bin "$ROOT/install.sh" >/dev/null 2>&1) \
    && [[ ! -e "$ABS_INSTALL" && ! -e "$RELATIVE_HOME/relative-bin" ]]; then
    pass 'installer independently rejects relative BIN_DIR'
else
    fail 'installer independently rejects relative BIN_DIR'
fi

if ! (cd "$RELATIVE_HOME" && HOME="$RELATIVE_HOME" \
    INSTALL_DIR=relative-install BIN_DIR="$ABS_BIN" "$ROOT/uninstall.sh" >/dev/null 2>&1) \
    && [[ ! -e "$RELATIVE_HOME/relative-install" && ! -e "$ABS_BIN" ]]; then
    pass 'uninstaller independently rejects relative INSTALL_DIR'
else
    fail 'uninstaller independently rejects relative INSTALL_DIR'
fi

if ! (cd "$RELATIVE_HOME" && HOME="$RELATIVE_HOME" \
    INSTALL_DIR="$ABS_INSTALL" BIN_DIR=relative-bin "$ROOT/uninstall.sh" >/dev/null 2>&1) \
    && [[ ! -e "$ABS_INSTALL" && ! -e "$RELATIVE_HOME/relative-bin" ]]; then
    pass 'uninstaller independently rejects relative BIN_DIR'
else
    fail 'uninstaller independently rejects relative BIN_DIR'
fi

FAULT_HOME="$TEMP_DIR/fault-home"
FAULT_INSTALL="$FAULT_HOME/share/macos-default-apps"
FAULT_COMMAND_BIN="$FAULT_HOME/bin"
FAULT_TOOLS="$TEMP_DIR/fault-tools"
mkdir -p "$FAULT_TOOLS"
cat >"$FAULT_TOOLS/ln" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == -s && "${2:-}" == "$FAIL_TARGET" && "${3:-}" == "$FAIL_LINK" ]]; then
    exit 42
fi
exec /bin/ln "$@"
EOF
chmod +x "$FAULT_TOOLS/ln"

if HOME="$FAULT_HOME" INSTALL_DIR="$FAULT_INSTALL" BIN_DIR="$FAULT_COMMAND_BIN" \
    "$ROOT/install.sh" >/dev/null; then
    printf 'previous managed command\n' >"$FAULT_INSTALL/default-apps"
    printf 'keep through rollback\n' >"$FAULT_INSTALL/user-note"
    rm "$FAULT_COMMAND_BIN/default-apps"
else
    fail 'fault-injection fixture installs'
fi

fault_status=0
HOME="$FAULT_HOME" PATH="$FAULT_TOOLS:/usr/bin:/bin" \
    INSTALL_DIR="$FAULT_INSTALL" BIN_DIR="$FAULT_COMMAND_BIN" \
    FAIL_TARGET="$FAULT_INSTALL/default-apps" FAIL_LINK="$FAULT_COMMAND_BIN/default-apps" \
    "$ROOT/install.sh" >"$TEMP_DIR/fault.out" 2>&1 || fault_status=$?
if [[ "$fault_status" == 42 ]] \
    && [[ "$(<"$FAULT_INSTALL/default-apps")" == 'previous managed command' ]] \
    && [[ "$(<"$FAULT_INSTALL/user-note")" == 'keep through rollback' ]] \
    && [[ ! -e "$FAULT_COMMAND_BIN/default-apps" ]] \
    && HOME="$FAULT_HOME" INSTALL_DIR="$FAULT_INSTALL" BIN_DIR="$FAULT_COMMAND_BIN" \
        "$ROOT/install.sh" >/dev/null \
    && cmp -s "$ROOT/bin/default-apps" "$FAULT_INSTALL/default-apps" \
    && [[ "$(readlink "$FAULT_COMMAND_BIN/default-apps")" == "$FAULT_INSTALL/default-apps" ]] \
    && [[ "$(<"$FAULT_INSTALL/user-note")" == 'keep through rollback' ]]; then
    pass 'failed replacement rolls back exactly and remains retryable'
else
    fail 'failed replacement rolls back exactly and remains retryable'
fi

printf 'Results: %s passed, %s failed\n' "$PASSED" "$FAILED"
exit "$FAILED"
