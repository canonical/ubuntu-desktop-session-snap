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

grep -qE '^ssh .*localhost$' "$SCRIPT" ||
	fail "the admin-console script must SSH to localhost for an unconfined shell"
grep -qE '^Exec=gnome-terminal -- /usr/bin/admin-console$' "$DESKTOP" ||
	fail "admin-console.desktop must launch /usr/bin/admin-console explicitly"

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
