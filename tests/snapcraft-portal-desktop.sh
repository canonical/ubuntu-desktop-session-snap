#!/bin/bash
set -euo pipefail

# xdg-desktop-portal picks one implementation per interface by matching
# the installed portals' UseIn= against XDG_CURRENT_DESKTOP. If the
# frontend is D-Bus activated before the host session wrapper has
# published ubuntu:GNOME to the user manager, it can see the pre-session
# value ("ubuntu"), skip gnome.portal (UseIn=gnome) and lock in
# gtk.portal as the last-resort fallback. gtk.portal has no
# GlobalShortcuts, so a client's shortcut never binds until the portal is
# restarted. The frontend app therefore pins the desktop name, and its
# XDG_DATA_DIRS must expose the content snap's portal files. The GNOME
# backend must stay D-Bus activatable on the name the frontend calls.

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

# Print the body of a top-level plug entry from the plugs: section.
plug_entry() {
	awk -v name="$1" '
		/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
		in_plugs && /^[^[:space:]#]/ { exit }
		in_plugs && $0 == "  " name ":" { in_entry = 1; next }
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

# Print the top-level environment block.
global_environment() {
	awk '
		/^environment:[[:space:]]*$/ { in_env = 1; next }
		in_env && /^[^[:space:]#]/ { exit }
		in_env { print }
	' "$YAML"
}

portal=$(app_entry xdg-desktop-portal)
[ -n "$portal" ] || fail "the xdg-desktop-portal app is missing"
grep -qx "    daemon: dbus" <<<"$portal" ||
	fail "the portal frontend must be D-Bus activated"
grep -qx "    daemon-scope: user" <<<"$portal" ||
	fail "the portal frontend must be a user daemon"
grep -qE "^      - dbus-freedesktop-portal-desktop$" <<<"$portal" ||
	fail "the portal frontend must be activatable on org.freedesktop.portal.Desktop"

desktop=$(sed -n 's/^      XDG_CURRENT_DESKTOP:[[:space:]]*//p' <<<"$portal")
[ -n "$desktop" ] ||
	fail "the portal frontend must pin XDG_CURRENT_DESKTOP so its implementation selection does not depend on activation timing"
case "${desktop,,}" in
*gnome*) ;;
*) fail "XDG_CURRENT_DESKTOP='$desktop' does not match gnome.portal's UseIn=gnome" ;;
esac

# shellcheck disable=SC2016 # the literal $SNAP path, not this shell's variable
data_share='$SNAP/gnome/usr/share'
grep -qF "$data_share" <<<"$(global_environment)" ||
	fail "XDG_DATA_DIRS must include the content snap's share directory so the portal files are found"
grep -qE "^      - dbus-portal-impl-gnome$" <<<"$portal" ||
	fail "the portal frontend must reference the GNOME backend plug"

backend=$(app_entry xdg-desktop-portal-gnome)
[ -n "$backend" ] || fail "the xdg-desktop-portal-gnome app is missing"
grep -qx "    daemon: dbus" <<<"$backend" ||
	fail "the GNOME portal backend must be D-Bus activated"
grep -qE "^      - dbus-freedesktop-impl-portal-gnome$" <<<"$backend" ||
	fail "the GNOME portal backend must be activatable on its implementation name"

slot=$(slot_entry dbus-freedesktop-impl-portal-gnome)
[ -n "$slot" ] || fail "the GNOME portal implementation slot is missing"
grep -qx "    name: org.freedesktop.impl.portal.desktop.gnome" <<<"$slot" ||
	fail "the GNOME portal slot must own org.freedesktop.impl.portal.desktop.gnome"

plug=$(plug_entry dbus-portal-impl-gnome)
[ -n "$plug" ] || fail "the GNOME portal implementation plug is missing"
grep -qx "    name: org.freedesktop.impl.portal.desktop.gnome" <<<"$plug" ||
	fail "the GNOME portal plug must name org.freedesktop.impl.portal.desktop.gnome"

# Nautilus 51 is the FileChooser portal backend and is called as
# org.gnome.Nautilus by the GNOME portal backend.
grep -qE "^      - dbus-gnome-nautilus-client$" <<<"$backend" ||
	fail "the GNOME portal backend must plug dbus-gnome-nautilus-client to call Nautilus"
nautilus=$(app_entry nautilus-service)
[ -n "$nautilus" ] || fail "the nautilus-service app is missing"
grep -qE "^      - dbus-gnome-nautilus$" <<<"$nautilus" ||
	fail "nautilus-service must own the dbus-gnome-nautilus slot"
nautilus_slot=$(slot_entry dbus-gnome-nautilus)
[ -n "$nautilus_slot" ] || fail "the Nautilus slot is missing"
grep -qx "    name: org.gnome.Nautilus" <<<"$nautilus_slot" ||
	fail "the Nautilus slot must own org.gnome.Nautilus"
nautilus_plug=$(plug_entry dbus-gnome-nautilus-client)
[ -n "$nautilus_plug" ] || fail "the Nautilus client plug is missing"
grep -qx "    name: org.gnome.Nautilus" <<<"$nautilus_plug" ||
	fail "the Nautilus client plug must name org.gnome.Nautilus"

printf 'PASS: the portal frontend pins the GNOME desktop and the backend stays D-Bus activatable\n'
