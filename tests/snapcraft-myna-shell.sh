#!/bin/bash
set -euo pipefail

# The myna-shell extension is built from a pinned canonical/myna commit
# and installed under the uuid directory gnome-shell keys it on. The
# shell's XDG_DATA_DIRS must include $SNAP/usr/share for it to be found,
# and the normal-session shell must seed the uuid into the session's
# dconf store (GNOME Shell only loads an extension listed in
# org.gnome.shell enabled-extensions).

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
YAML="$ROOT/snap/snapcraft.yaml"
SEED="$ROOT/scripts/seed-myna-shell-extension.sh"
RUN_SHELL="$ROOT/scripts/run-gnome-shell.sh"
UUID=myna-shell@canonical.com

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$YAML" ] || fail "snapcraft.yaml is missing: $YAML"
[ -f "$SEED" ] || fail "the myna-shell seeder is missing: $SEED"
[ -f "$RUN_SHELL" ] || fail "the shell launcher is missing: $RUN_SHELL"

# Print the body of a top-level part from the parts: section.
part_entry() {
	awk -v name="$1" '
		/^parts:[[:space:]]*$/ { in_parts = 1; next }
		in_parts && /^[^[:space:]#]/ { exit }
		in_parts && $0 == "  " name ":" { in_entry = 1; next }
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

part=$(part_entry myna-shell)
[ -n "$part" ] || fail "the myna-shell part is missing"

grep -qx "    source: https://github.com/canonical/myna.git" <<<"$part" ||
	fail "the myna-shell part must build from the canonical/myna git repository"
grep -qx "    source-type: git" <<<"$part" ||
	fail "the myna-shell source must be a git source"
sed -n 's/^    source-commit:[[:space:]]*\([0-9a-f]\{40\}\)[[:space:]]*$/\1/p' \
	<<<"$part" | grep -q . ||
	fail "the myna-shell part must pin a full 40-character source-commit"
# The pin only stays a pin if the source is not a moving branch/tag, and
# a shallow clone needs the full commit (craft-parts' clone-at-commit).
grep -qx "    source-depth: 1" <<<"$part" ||
	fail "the myna-shell part must use a shallow clone of the pinned commit"
if grep -qE "^    (source-branch|source-tag):" <<<"$part"; then
	fail "the myna-shell pin must not be a branch or tag"
fi

grep -qF "usr/share/gnome-shell/extensions/$UUID" <<<"$part" ||
	fail "the myna-shell part must install under gnome-shell/extensions/$UUID"
grep -qx "      - usr/share/gnome-shell/extensions/$UUID" <<<"$part" ||
	fail "the myna-shell part must prime the extension directory"

# The build takes the directory name from metadata.json and must refuse a
# uuid other than the one the seeder enables; the two cannot drift.
grep -qF '"$uuid" != "myna-shell@canonical.com"' <<<"$part" ||
	fail "the build must refuse a metadata.json uuid other than $UUID"
grep -qx "uuid=$UUID" "$SEED" ||
	fail "the seeder must enable $UUID"

# The shell must search $SNAP/usr/share, or the installed extension is
# invisible however it is enabled.
shell_app=$(app_entry gnome-shell)
[ -n "$shell_app" ] || fail "the gnome-shell app is missing"
grep -q 'XDG_DATA_DIRS:.*\$SNAP/usr/share' <<<"$shell_app" ||
	fail "the gnome-shell app's XDG_DATA_DIRS must include \$SNAP/usr/share"

# The extension's client edge to the myna snap's dictation daemon. snapd
# only generates the dbus rules when the plug and the slot carry the same
# name, and the shell app (which runs the extension) must reference it.
plug=$(awk '
	/^  dbus-myna-dictation-client:/ { in_entry = 1; next }
	in_entry && /^  [^[:space:]]/ { exit }
	in_entry { print }
' "$YAML")
[ -n "$plug" ] || fail "the dbus-myna-dictation-client plug is missing"
grep -qx "    interface: dbus" <<<"$plug" ||
	fail "the myna dictation client edge must be a dbus plug"
grep -qx "    name: com.canonical.Myna.Dictation" <<<"$plug" ||
	fail "the myna dictation plug must name com.canonical.Myna.Dictation"
grep -qE "^[[:space:]]+- dbus-myna-dictation-client$" <<<"$shell_app" ||
	fail "the gnome-shell app must reference dbus-myna-dictation-client"

# The renderer's lifetime: the shell owns com.canonical.Myna.HudHost while a
# privileged renderer runs, and the HUD exits when the name vanishes. The
# slot must be declared and referenced by the shell app (the bind lands in
# the shell's profile), or disabling the extension cannot stop the HUD.
slot=$(awk '
	/^  dbus-myna-hud-host:/ { in_entry = 1; next }
	in_entry && /^  [^[:space:]]/ { exit }
	in_entry { print }
' "$YAML")
[ -n "$slot" ] || fail "the dbus-myna-hud-host slot is missing"
grep -qx "    interface: dbus" <<<"$slot" ||
	fail "the renderer lifetime slot must be a dbus slot"
grep -qx "    name: com.canonical.Myna.HudHost" <<<"$slot" ||
	fail "the renderer lifetime slot must own com.canonical.Myna.HudHost"
grep -qE "^[[:space:]]+- dbus-myna-hud-host$" <<<"$shell_app" ||
	fail "the gnome-shell app must reference dbus-myna-hud-host"

# The normal Ubuntu session (--mode=ubuntu) must run the seeder before
# the shell starts; the greeter and the wizard must not.
grep -q 'seed-myna-shell-extension.sh' "$RUN_SHELL" ||
	fail "run-gnome-shell.sh must seed the myna-shell extension"
awk '
	/if \[ "\$normal_user" = true \]; then/ { gate = 1 }
	gate && /seed-myna-shell-extension\.sh/ { found = 1 }
	END { exit !found }
' "$RUN_SHELL" ||
	fail "the seeder must be gated on --mode=ubuntu"

printf 'PASS: the session snap builds the pinned myna-shell extension, finds it on the shell data path and seeds its uuid\n'
