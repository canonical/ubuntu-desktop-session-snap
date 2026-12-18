#!/bin/bash
set -euo pipefail

# Preserve the host admin-console escape hatch on the thin base: the
# session snap's stock core26 base has no /usr/bin/admin-console, so the
# script is shipped in the snap and bind-mounted at the standard path.
# The desktop entry's explicit gnome-terminal command runs that script on
# the host; ssh-keys gives the terminal server /usr/bin/ssh access.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
YAML="$ROOT/snap/snapcraft.yaml"
SCRIPT="$ROOT/scripts/usr/bin/admin-console"
DESKTOP="$ROOT/scripts/usr/share/applications/admin-console.desktop"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$YAML" ] || fail "snapcraft.yaml is missing: $YAML"
[ -x "$SCRIPT" ] || fail "the admin-console script is missing or not executable: $SCRIPT"
[ -f "$DESKTOP" ] || fail "the admin-console desktop entry is missing: $DESKTOP"

grep -qF 'exec ssh ' "$SCRIPT" ||
	fail "the admin-console script must exec ssh"
grep -qF 'localhost "$@"' "$SCRIPT" ||
	fail "the admin-console script must SSH to localhost and forward arguments"
grep -qF 'if [ "$#" -eq 0 ] && [ -t 0 ] && [ -t 1 ]; then' "$SCRIPT" ||
	fail "the admin-console reminder must be interactive-only"
grep -qF 'Changes here (especially with sudo) affect the whole device.' "$SCRIPT" ||
	fail "the admin-console interactive reminder is missing"
grep -qx 'Exec=gnome-terminal --class=UbuntuCoreShell -- /usr/bin/admin-console' "$DESKTOP" ||
	fail "admin-console.desktop must launch /usr/bin/admin-console with its own WM class"
grep -qx 'StartupWMClass=UbuntuCoreShell' "$DESKTOP" ||
	fail "admin-console.desktop must match its WM class for icon grouping"
grep -qx 'Name=Ubuntu Core Shell' "$DESKTOP" ||
	fail "admin-console.desktop must be named Ubuntu Core Shell"
grep -qx 'Comment=Ubuntu Core system shell (changes affect the device)' "$DESKTOP" ||
	fail "admin-console.desktop must explain that it is the Ubuntu Core system shell"
grep -qx 'NoDisplay=true' "$DESKTOP" ||
	fail "admin-console.desktop must be hidden from the app grid"
grep -qx 'Icon=org.ubuntu.UbuntuCoreShell' "$DESKTOP" ||
	fail "admin-console.desktop must have a distinct icon"
grep -qE '^Keywords=.*;$' "$DESKTOP" ||
	fail "admin-console.desktop Keywords must end with a semicolon"
icon="$ROOT/scripts/usr/share/icons/hicolor/scalable/apps/org.ubuntu.UbuntuCoreShell.svg"
[ -f "$icon" ] || fail "the Ubuntu Core Shell icon is missing: $icon"
grep -qF '<svg ' "$icon" || fail "the Ubuntu Core Shell icon is not SVG"
if command -v desktop-file-validate >/dev/null 2>&1; then
	desktop-file-validate "$DESKTOP" ||
		fail "admin-console.desktop fails desktop-file-validate"
fi

launcher="$ROOT/scripts/core-shell"
[ -x "$launcher" ] || fail "the Ubuntu Core Shell launcher is missing: $launcher"
grep -qF 'gnome/usr/bin/gnome-terminal' "$launcher" ||
	fail "core-shell must launch the session's GNOME Terminal"
grep -qF -- '--class=UbuntuCoreShell -- /usr/bin/admin-console' "$launcher" ||
	fail "core-shell must launch admin-console with its own WM class"

RUN_SHELL="$ROOT/scripts/run-gnome-shell.sh"
grep -q 'seed-core-shell-keybinding.sh' "$RUN_SHELL" ||
	fail "run-gnome-shell.sh must seed the Ubuntu Core Shell shortcut"
awk '
	/if \[ "\$normal_user" = true \]; then/ { gate = 1 }
	gate && /seed-core-shell-keybinding\.sh/ { found = 1 }
	END { exit !found }
' "$RUN_SHELL" ||
	fail "the shortcut seeder must be gated on --mode=ubuntu"

# The script path must be exposed through a layout at /usr/bin/admin-console.
awk '
	/^layout:[[:space:]]*$/ { in_layout = 1; next }
	in_layout && /^[^[:space:]#]/ { exit }
	in_layout && $0 == "  /usr/bin/admin-console:" { in_entry = 1; next }
	in_entry && /^  [^[:space:]]/ { exit }
	in_entry { print }
' "$YAML" | grep -qx '    bind-file: $SNAP/usr/bin/admin-console' ||
	fail "the /usr/bin/admin-console layout must bind $SNAP/usr/bin/admin-console"

# The terminal server must get ssh-keys rules for the admin-console script.
terminal_app=$(awk '
	/^apps:[[:space:]]*$/ { in_apps = 1; next }
	in_apps && /^[^[:space:]#]/ { exit }
	in_apps && $0 == "  gnome-terminal-server:" { in_entry = 1; next }
	in_entry && /^  [^[:space:]]/ { exit }
	in_entry { print }
' "$YAML")
[ -n "$terminal_app" ] || fail "the gnome-terminal-server app is missing"
grep -qE "^[[:space:]]+- ssh-keys$" <<<"$terminal_app" ||
	fail "gnome-terminal-server must reference ssh-keys for admin-console"

printf 'PASS: the session snap preserves the host admin-console escape hatch\n'
