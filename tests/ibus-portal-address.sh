#!/bin/bash
set -euo pipefail

# The session publishes the IBus daemon address in the flat
# ~/.config/ibus/bus/ubuntu-desktop-session file and in the
# IBUS_ADDRESS_FILE environment variable. The portal must use it before
# falling back to IBus's standard per-display file, so a session without the
# published address keeps working.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/run-ibus-portal.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/snap" "$TMP/config/ibus/bus" "$TMP/empty-config"
cat > "$TMP/snap/run.sh" <<'EOF'
#!/bin/sh
printf 'IBUS_ADDRESS=%s\nargs %s\n' "${IBUS_ADDRESS:-}" "$*" >> "$CALL_LOG"
EOF
chmod +x "$TMP/snap/run.sh"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -x "$HELPER" ] || fail "portal wrapper is missing or not executable: $HELPER"

machine_id=$(cat /etc/machine-id)
fallback_file="$TMP/config/ibus/bus/${machine_id}-unix-wayland-0"
printf 'IBUS_ADDRESS=unix:path=/fallback\n' > "$fallback_file"
published_file="$TMP/published-address"
printf 'IBUS_ADDRESS=unix:path=/published\n' > "$published_file"
empty_file="$TMP/empty-address"
: > "$empty_file"

run_case() {
	local name=$1 want=$2
	shift 2
	local calls="$TMP/$name.calls"
	: > "$calls"
	env -u IBUS_ADDRESS -u IBUS_ADDRESS_FILE "$@" \
		PATH="$PATH" \
		SNAP="$TMP/snap" \
		XDG_CONFIG_HOME="$TMP/config" \
		WAYLAND_DISPLAY=wayland-0 \
		CALL_LOG="$calls" \
		"$HELPER" >/dev/null 2>"$TMP/$name.err"
	local got
	got=$(sed -n 's/^IBUS_ADDRESS=//p' "$calls")
	[ "$got" = "$want" ] || {
		cat "$calls" >&2
		cat "$TMP/$name.err" >&2
		fail "$name: portal got '$got', expected '$want'"
	}
	grep -Fq 'args /usr/libexec/ibus-portal' "$calls" ||
		fail "$name: the portal command was not started"
}

run_case explicit unix:path=/explicit IBUS_ADDRESS=unix:path=/explicit
run_case published unix:path=/published IBUS_ADDRESS_FILE="$published_file"
run_case explicit-wins unix:path=/explicit \
	IBUS_ADDRESS=unix:path=/explicit IBUS_ADDRESS_FILE="$published_file"
run_case empty-published-falls-back unix:path=/fallback IBUS_ADDRESS_FILE="$empty_file"
run_case fallback unix:path=/fallback

if env -u IBUS_ADDRESS -u IBUS_ADDRESS_FILE \
	PATH="$PATH" \
	SNAP="$TMP/snap" \
	XDG_CONFIG_HOME="$TMP/empty-config" \
	WAYLAND_DISPLAY=wayland-0 \
	CALL_LOG="$TMP/missing.calls" \
	"$HELPER" >/dev/null 2>"$TMP/missing.err"; then
	fail 'a missing IBus address unexpectedly succeeded'
fi
grep -Fq 'Unable to locate the IBus address for display wayland-0' "$TMP/missing.err" ||
	fail 'the missing-address error was not reported'

printf 'PASS: the portal uses the published IBus address and keeps the per-display fallback\n'
