#!/bin/bash
set -euo pipefail

# The pipewire provider snap binds its sockets directly in the host user
# runtime directory (/run/user/<uid>/pipewire-0 and pulse/native). Session
# apps run with a snap-private XDG_RUNTIME_DIR, so every app that plugs
# pipewire must point PIPEWIRE_RUNTIME_DIR at the host runtime directory
# instead of the removed snap.gnome-desktop-runtime path.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
YAML="$ROOT/snap/snapcraft.yaml"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$YAML" ] || fail "snapcraft.yaml is missing: $YAML"

# Print the body of an app entry from the apps: section.
app_entry() {
	awk -v name="$1" '
		/^apps:[[:space:]]*$/ { in_apps = 1; next }
		in_apps && /^[^[:space:]#]/ { exit }
		in_apps && $0 == "  " name ":" { in_entry = 1; next }
		in_entry && /^  [^[:space:]]/ { exit }
		in_entry { print }
	' "$YAML"
}

if grep -qE '^[[:space:]]*PIPEWIRE_RUNTIME_DIR:.*snap\.gnome-desktop-runtime' "$YAML"; then
	fail "PIPEWIRE_RUNTIME_DIR still points at the removed snap.gnome-desktop-runtime directory"
fi

checked=0
while IFS= read -r app; do
	body=$(app_entry "$app")
	[ -n "$body" ] || continue
	grep -qx '      - pipewire' <<<"$body" || continue
	grep -qx '      PIPEWIRE_RUNTIME_DIR: /run/user/\$SNAP_UID' <<<"$body" ||
		fail "$app plugs pipewire but does not set PIPEWIRE_RUNTIME_DIR to the host runtime dir"
	checked=$((checked + 1))
done < <(awk '
	/^apps:[[:space:]]*$/ { in_apps = 1; next }
	in_apps && /^[^[:space:]#]/ { exit }
	in_apps && /^  [A-Za-z0-9_.-]+:[[:space:]]*$/ {
		line = $0
		sub(/:.*/, "", line)
		sub(/^  /, "", line)
		print line
	}
' "$YAML")

[ "$checked" -gt 0 ] || fail "no apps plugging pipewire were found"

printf 'PASS: every session app using PipeWire points at the host runtime dir\n'
