#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
YAML="$ROOT/snap/snapcraft.yaml"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$YAML" ] || fail "snapcraft.yaml is missing: $YAML"

# The normal session runs exactly one IBus daemon: the child GNOME Shell
# spawns through the ibus-bin shim. A parallel dbus-activated ibus-service
# would race it for org.freedesktop.IBus and, once activated, write its
# address to the snap-private config dir no classic client can read.
if grep -qE '^  ibus-service:' "$YAML"; then
	fail "the ibus-service app must be removed; GNOME Shell's child daemon owns org.freedesktop.IBus via the dbus-ibus slot"
fi

# gnome-shell spawns the daemon, so its app must carry the two personal-files
# plugs that let the confined daemon write its address file and socket under
# the real home.
shell_plugs=$(awk '/^  gnome-shell:/{f=1; next} f && /^  [a-z]/{f=0} f && /^    plugs:/{p=1; next} p && /^  [a-z]/{p=0} p{print}' "$YAML")
for plug in ibus-address ibus-cache; do
	grep -qE "^[[:space:]]+- $plug\$" <<<"$shell_plugs" ||
		fail "gnome-shell must reference the $plug plug"
done

# run-session.sh builds the GTK IBus module cache from the gnome-46 content
# provider before any GTK client starts; the launcher must reference the
# content plug so its rules land in the launcher's profile.
launcher_plugs=$(awk '/^  ubuntu-desktop-session:/{f=1; next} f && /^  [a-z]/{f=0} f && /^    plugs:/{p=1; next} p && /^  [a-z]/{p=0} p{print}' "$YAML")
grep -qE "^[[:space:]]+- gnome-46-2404\$" <<<"$launcher_plugs" ||
	fail "the ubuntu-desktop-session launcher must reference the gnome-46-2404 plug"

# The portal is an IBus client: it reads the published address under
# ~/.config/ibus/bus and connects to the daemon's socket under ~/.cache/ibus;
# desktop-legacy grants both, like the session's other IBus clients.
portal_plugs=$(awk '/^  ibus-portal-service:/{f=1; next} f && /^  [a-z]/{f=0} f && /^    plugs:/{p=1; next} p && /^  [a-z]/{p=0} p{print}' "$YAML")
grep -qE "^[[:space:]]+- desktop-legacy\$" <<<"$portal_plugs" ||
	fail "ibus-portal-service must reference the desktop-legacy plug for the IBus address/socket"

# The default xkb engine's simple.xml component execs this helper at its
# compiled-in path; without the bind `ibus engine xkb:us::eng` hangs and the
# session has no global engine.
grep -Fxq '  /usr/libexec/ibus-engine-simple:' "$YAML" ||
	fail "the /usr/libexec/ibus-engine-simple layout is missing"
grep -Fxq '    bind-file: $SNAP/gnome/usr/libexec/ibus-engine-simple' "$YAML" ||
	fail "the ibus-engine-simple layout must bind the gnome content helper"

printf 'PASS: snapcraft wires one IBus daemon with real-home paths, the default engine and the GTK content plug\n'
