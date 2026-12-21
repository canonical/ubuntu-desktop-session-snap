#!/bin/bash
set -euo pipefail

# Printing clients in the session snap reach cupsd through the
# cups-control interface (/run/cups/cups.sock and the
# org.cups.cupsd.Notifier signals on the system bus). The Settings
# Printers panel (gnome-control-center), the print notifications daemon
# (gsd-print-notifications), and both portal backends
# (xdg-desktop-portal-gnome, xdg-desktop-portal-gtk) must carry the plug
# and avahi-observe; the panel
# also spawns its test-page renderer from a compiled-in absolute path
# that the content snap supplies through a layout bind, and reads the
# testprint file through CUPS_DATADIR. The printer add path calls the
# session-bus service org.fedoraproject.Config.Printing, provided by the
# system-config-printer app; its wrapper also sets CUPSHELPERS_XMLDIR to
# the content snap's cupshelpers data. The panel and the print
# notifications daemon also need avahi-observe for Avahi's D-Bus peer
# checks, and the panel calls PackageKit through packagekit-session.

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

# Print the body of a slot entry from the slots: section.
slot_entry() {
	awk -v name="$1" '
		/^slots:[[:space:]]*$/ { in_slots = 1; next }
		in_slots && /^[^[:space:]#]/ { exit }
		in_slots && $0 == "  " name ":" { in_entry = 1; next }
		in_entry && /^  [^[:space:]]/ { exit }
		in_entry { print }
	' "$YAML"
}

# The plug must be declared with the cups-control interface.
awk '
	/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
	in_plugs && /^[^[:space:]#]/ { exit }
	in_plugs && $0 == "  cups-control:" { found = 1 }
	END { exit !found }
' "$YAML" || fail "the cups-control plug is not declared in the plugs: section"

grep -qE "^    interface: cups-control$" "$YAML" ||
	fail "the cups-control plug must use the cups-control interface"

# The avahi-observe plug must be declared with the avahi-observe interface.
awk '
	/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
	in_plugs && /^[^[:space:]#]/ { exit }
	in_plugs && $0 == "  avahi-observe:" { found = 1 }
	END { exit !found }
' "$YAML" || fail "the avahi-observe plug is not declared in the plugs: section"

grep -qE "^    interface: avahi-observe$" "$YAML" ||
	fail "the avahi-observe plug must use the avahi-observe interface"

# The packagekit-session plug must be a session-bus dbus plug for PackageKit.
pk_plug=$(awk '
	/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
	in_plugs && /^[^[:space:]#]/ { exit }
	in_plugs && $0 == "  packagekit-session:" { in_entry = 1; next }
	in_entry && /^  [^[:space:]]/ { exit }
	in_entry { print }
' "$YAML")
[ -n "$pk_plug" ] || fail "the packagekit-session plug is not declared in the plugs: section"
grep -qE '^    interface: dbus$' <<<"$pk_plug" ||
	fail "packagekit-session must use the dbus interface"
grep -qE '^    bus: session$' <<<"$pk_plug" ||
	fail "packagekit-session must be on the session bus"
grep -qE '^    name: org\.freedesktop\.PackageKit$' <<<"$pk_plug" ||
	fail "packagekit-session must name org.freedesktop.PackageKit"

for app in gnome-control-center gsd-print-notifications \
	xdg-desktop-portal-gnome xdg-desktop-portal-gtk; do
	body=$(app_entry "$app")
	[ -n "$body" ] || fail "the $app app is missing"
	grep -qE "^[[:space:]]+- cups-control$" <<<"$body" ||
		fail "$app must reference the cups-control plug to reach cupsd"
	grep -qE "^[[:space:]]+- avahi-observe$" <<<"$body" ||
		fail "$app must reference the avahi-observe plug for Avahi D-Bus peer checks"
done

cc_body=$(app_entry gnome-control-center)
grep -qE "^[[:space:]]+- polkit-agent$" <<<"$cc_body" ||
	fail "gnome-control-center must keep its polkit-agent reference"
grep -qE "^[[:space:]]+- packagekit-session$" <<<"$cc_body" ||
	fail "gnome-control-center must reference the packagekit-session plug"
grep -qE '^      CUPS_DATADIR: \$SNAP/gnome/usr/share/cups$' <<<"$cc_body" ||
	fail "gnome-control-center must set CUPS_DATADIR to the content snap's cups data dir"

scp_body=$(app_entry system-config-printer)
[ -n "$scp_body" ] || fail "the system-config-printer app is missing"
grep -qE "^[[:space:]]+- cups-control$" <<<"$scp_body" ||
	fail "system-config-printer must reference the cups-control plug"
grep -qE "^[[:space:]]+- dbus-fedoraproject-config-printing$" <<<"$scp_body" ||
	fail "system-config-printer must own the org.fedoraproject.Config.Printing slot"
grep -qE '^    command: run-scp-dbus-service\.sh$' <<<"$scp_body" ||
	fail "system-config-printer must run through run-scp-dbus-service.sh"

scp_slot=$(slot_entry dbus-fedoraproject-config-printing)
[ -n "$scp_slot" ] || fail "the dbus-fedoraproject-config-printing slot is missing"
grep -qE '^    interface: dbus$' <<<"$scp_slot" ||
	fail "dbus-fedoraproject-config-printing must use the dbus interface"
grep -qE '^    bus: session$' <<<"$scp_slot" ||
	fail "dbus-fedoraproject-config-printing must be on the session bus"
grep -qE '^    name: org\.fedoraproject\.Config\.Printing$' <<<"$scp_slot" ||
	fail "dbus-fedoraproject-config-printing must own org.fedoraproject.Config.Printing"

[ -x "$ROOT/scripts/run-scp-dbus-service.sh" ] ||
	fail "the system-config-printer wrapper is missing or not executable"
grep -qE '^CUPSHELPERS_XMLDIR="\$SNAP/gnome/etc/cupshelpers"$' \
	"$ROOT/scripts/run-scp-dbus-service.sh" ||
	fail "the system-config-printer wrapper must set CUPSHELPERS_XMLDIR to the content snap's cupshelpers dir"

grep -Fxq '  /usr/libexec/gnome-control-center-print-renderer:' "$YAML" ||
	fail "the gnome-control-center-print-renderer layout is missing"
grep -Fxq '    bind-file: $SNAP/gnome/usr/libexec/gnome-control-center-print-renderer' "$YAML" ||
	fail "the gnome-control-center-print-renderer layout must bind the gnome content helper"

printf 'PASS: the session printing clients carry cups-control, avahi-observe and packagekit-session, the panel renderer is bound, and the printing D-Bus service is provided\n'
