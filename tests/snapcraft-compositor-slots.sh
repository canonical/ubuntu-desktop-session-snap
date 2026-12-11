#!/bin/bash
set -euo pipefail

# The session snap is the only Wayland/X11 server on a Core Desktop
# image: gnome-shell (mutter) owns the compositor sockets. A snapped HUD
# (Myna) can only reach them through the wayland and x11 interfaces,
# which require this snap to provide the slots. The x11 base declaration
# allows an app-provided slot; its connected-plug rules then bind-mount
# the session snap's private /tmp/.X11-unix into the client. The slots
# must stay app-scoped to the compositor apps, otherwise their
# permanent-slot privileges (sys_admin, /dev/input) would be added to
# every app of this snap.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
YAML="$ROOT/snap/snapcraft.yaml"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$YAML" ] || fail "snapcraft.yaml is missing: $YAML"

# Print the body of a top-level slot entry from the slots: section.
slot_entry() {
	awk -v name="$1" '
		/^slots:[[:space:]]*$/ { in_slots = 1; next }
		in_slots && /^[^[:space:]#]/ { exit }
		in_slots && $0 == "  " name ":" { in_entry = 1; next }
		in_entry && /^  [^[:space:]]/ { exit }
		in_entry { print }
	' "$YAML"
}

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

for slot in wayland x11; do
	body=$(slot_entry "$slot")
	[ -n "$body" ] ||
		fail "the top-level slots section must declare the $slot slot"
	grep -qx "    interface: $slot" <<<"$body" ||
		fail "the $slot slot must use the $slot interface"
done

# The app-level references are what scope the slots; they are not
# optional. Both the launcher (which dispatches to the compositor) and
# the gnome-shell app bind the Xwayland socket.
for app in ubuntu-desktop-session gnome-shell; do
	body=$(app_entry "$app")
	[ -n "$body" ] || fail "the $app app is missing"
	for slot in wayland x11; do
		grep -qE "^[[:space:]]+- $slot\$" <<<"$body" ||
			fail "$app must reference the $slot slot so it stays app-scoped"
	done
done

printf 'PASS: the session snap exports the compositor wayland/x11 slots to connected snaps\n'
