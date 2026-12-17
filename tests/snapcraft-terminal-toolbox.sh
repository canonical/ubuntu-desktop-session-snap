#!/bin/bash
set -euo pipefail

# The GNOME Terminal default profile runs the distrobox snap's
# toolbox-shell client, which needs the toolbox interface's socket and
# direct-exec rules. gnome-terminal-server is the app that spawns terminal
# commands, so the plug must be declared and referenced by that app only
# (an app-referenced plug scopes its rules to that app).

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

# The plug must be declared with the toolbox interface.
awk '
	/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
	in_plugs && /^[^[:space:]#]/ { exit }
	in_plugs && $0 == "  toolbox:" { found = 1 }
	END { exit !found }
' "$YAML" || fail "the toolbox plug is not declared in the plugs: section"

awk '
	/^plugs:[[:space:]]*$/ { in_plugs = 1; next }
	in_plugs && /^[^[:space:]#]/ { exit }
	in_plugs && $0 == "  toolbox:" { in_entry = 1; next }
	in_entry && /^  [^[:space:]]/ { exit }
	in_entry { print }
' "$YAML" | grep -qx "    interface: toolbox" ||
	fail "the toolbox plug must use the toolbox interface"

terminal_app=$(app_entry gnome-terminal-server)
[ -n "$terminal_app" ] || fail "the gnome-terminal-server app is missing"
grep -qE "^[[:space:]]+- toolbox$" <<<"$terminal_app" ||
	fail "gnome-terminal-server must reference the toolbox plug to run toolbox-shell"

# Scope the plug to gnome-terminal-server: no other app may reference it.
other_refs=$(awk '
	/^apps:[[:space:]]*$/ { in_apps = 1; next }
	in_apps && /^[^[:space:]#]/ { exit }
	in_apps && /^  [^[:space:]]/ {
		app = $1
		sub(/:$/, "", app)
		next
	}
	in_apps && /^[[:space:]]+- toolbox$/ && app != "gnome-terminal-server" {
		print app
	}
' "$YAML")
[ -z "$other_refs" ] ||
	fail "the toolbox plug must be referenced only by gnome-terminal-server (also by: $other_refs)"

printf 'PASS: gnome-terminal-server alone carries the toolbox plug for the default terminal\n'
