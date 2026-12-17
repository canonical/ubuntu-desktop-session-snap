#!/bin/bash
set -euo pipefail

# The isolated-container filtered D-Bus proxy runs as the distrobox
# toolboxd app. Session services that receive its calls need the dbus
# slot receiver rules from snapd, and those slots must be scoped to the
# owning app so the receiver grant does not land in every session app
# profile. Guard the session-side ownership/scoping.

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

# Print apps that reference a slot name.
apps_referencing_slot() {
	awk -v slot="$1" '
		/^apps:[[:space:]]*$/ { in_apps = 1; next }
		in_apps && /^[^[:space:]#]/ { exit }
		in_apps && /^  [^[:space:]]/ {
			app = $1
			sub(/:$/, "", app)
			next
		}
		in_apps && $0 == "      - " slot { print app }
	' "$YAML"
}

require_slot_for_apps() {
	local slot="$1"
	shift
	local app body refs want
	for app in "$@"; do
		body=$(app_entry "$app")
		[ -n "$body" ] || fail "the $app app is missing"
		grep -qE "^[[:space:]]+- $slot$" <<<"$body" ||
			fail "$app must reference the $slot slot"
	done
	refs=$(apps_referencing_slot "$slot" | sort)
	want=$(printf '%s\n' "$@" | sort)
	[ "$refs" = "$want" ] ||
		fail "$slot must be referenced only by $* (found: ${refs:-none})"
}

# Each slot must exist at the top level with the expected dbus name.
require_slot_name() {
	local slot="$1" name="$2"
	awk -v slot="$slot" -v name="$name" '
		/^slots:[[:space:]]*$/ { in_slots = 1; next }
		in_slots && /^[^[:space:]#]/ { exit }
		in_slots && $0 == "  " slot ":" { in_entry = 1; next }
		in_entry && /^  [^[:space:]]/ { exit }
		in_entry && $0 == "    name: " name { found = 1 }
		END { exit !found }
	' "$YAML" || fail "slot $slot must declare name $name"
}

require_slot_name dbus-freedesktop-notifications org.freedesktop.Notifications
require_slot_name dbus-gnome-screensaver org.gnome.ScreenSaver
require_slot_name dbus-freedesktop-screensaver org.freedesktop.ScreenSaver
require_slot_name dbus-gsd-screensaverproxy org.gnome.SettingsDaemon.ScreensaverProxy
require_slot_name dbus-kde-statusnotifier org.kde.StatusNotifierWatcher

require_slot_for_apps dbus-freedesktop-notifications gnome-shell gnome-shell-notifications
require_slot_for_apps dbus-gnome-screensaver gnome-shell-screensaver
require_slot_for_apps dbus-freedesktop-screensaver gsd-screensaver-proxy
require_slot_for_apps dbus-gsd-screensaverproxy gsd-screensaver-proxy
require_slot_for_apps dbus-kde-statusnotifier gnome-shell

printf 'PASS: session D-Bus service slots are scoped for filtered-proxy receivers\n'
