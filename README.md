# macOS Default Apps

`default-apps` inspects and changes macOS handlers for file extensions, URL
schemes, and existing files.

```bash
default-apps list
default-apps get .md .pdf
default-apps set .md Obsidian
default-apps set https: Safari
```

Reading handlers uses macOS AppKit through `osascript`. Changing a handler uses
[`duti`](https://github.com/moretension/duti); install it with
`brew install duti`. An application may be supplied as a name, `.app` path, or
bundle identifier.

## Install and remove

```bash
./install.sh
./uninstall.sh
```

The default locations are `~/.local/share/macos-default-apps` and
`~/.local/bin/default-apps`. Absolute `INSTALL_DIR` and `BIN_DIR` paths may
override them. Both overrides must be absolute, and removal must use the same
values that installation used.

The installer validates its packaged command before changing destination state,
refuses foreign directories and command collisions, and rolls back a failed
replacement so it can be retried safely. Reinstall preserves non-project files;
uninstall removes only the owned command and marker and preserves unexpected
files.

## Test

```bash
bash tests/test.sh
```

The suite injects fake AppKit, plist, and duti boundaries, so it does not change
the machine's actual default applications.

## Tested platform

- macOS 15.7.7 (24G720)
- Apple Bash 3.2.57
- macOS `/usr/bin/osascript` and `/usr/bin/plutil`
- duti 1.5.4_1

GitHub Actions also runs the injected-boundary suite on the `macos-14` runner.
