#!/bin/bash
set -euo pipefail

# GNOME Shell is the session's GUI polkit authentication agent: it registers
# with polkitd from js/ui/components/polkitAgent.js when the user session
# starts. The polkit-agent interface supplies the AppArmor rules for that
# registration (and for the agent callbacks, the accounts-daemon lookups and
# the helper). A plug that no app references contributes no rules, so the
# gnome-shell app must carry it - not only gnome-control-center, whose
# reference used to leave the shell without an agent (the acceptance run had
# to serve the prompt with pkttyagent over SSH).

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

# The plug must be declared with the polkit-agent interface.
awk '
	/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
	in_plugs && /^[^[:space:]#]/ { exit }
	in_plugs && $0 == "  polkit-agent:" { found = 1 }
	END { exit !found }
' "$YAML" || fail "the polkit-agent plug is not declared in the plugs: section"

grep -qE "^    interface: polkit-agent$" "$YAML" ||
	fail "the polkit-agent plug must use the polkit-agent interface"

shell_app=$(app_entry gnome-shell)
[ -n "$shell_app" ] || fail "the gnome-shell app is missing"
grep -qE "^[[:space:]]+- polkit-agent$" <<<"$shell_app" ||
	fail "gnome-shell must reference the polkit-agent plug so the shell can register as the session's agent"

# g-c-c keeps its reference (its file choosers and admin pages rely on the
# same interface); this guards against "moving" the plug instead of adding
# the shell reference.
cc_app=$(app_entry gnome-control-center)
grep -qE "^[[:space:]]+- polkit-agent$" <<<"$cc_app" ||
	fail "gnome-control-center must keep its polkit-agent reference"

printf 'PASS: the shell carries the polkit-agent rules that make it the session authentication agent\n'
