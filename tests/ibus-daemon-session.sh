#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/ibus-bin/ibus-daemon"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/snap/gnome/usr/bin"
cat > "$TMP/bin/id" <<'EOF'
#!/bin/sh
if [ "${1:-}" = -u ]; then
	printf '%s\n' "${TEST_UID:-1000}"
else
	exec /usr/bin/id "$@"
fi
EOF
cat > "$TMP/snap/gnome/usr/bin/ibus-daemon" <<'EOF'
#!/bin/sh
printf 'daemon %s %s\nIBUS_ADDRESS_FILE=%s\n' "$0" "$*" \
	"${IBUS_ADDRESS_FILE:-}" >> "$CALL_LOG"
EOF
chmod +x "$TMP/bin/id" "$TMP/snap/gnome/usr/bin/ibus-daemon"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -x "$HELPER" ] || fail "shim is missing or not executable: $HELPER"

calls="$TMP/calls"
CALL_LOG="$calls" \
PATH="$TMP/bin:$PATH" \
SNAP="$TMP/snap" \
SNAP_REAL_HOME="$TMP/real-home" \
TEST_UID=1000 \
	"$HELPER" --panel disable --xim

got=$(sed -E 's/(dbus-ubuntu-desktop-session-1000-)[0-9]+/\1<PID>/' "$calls")
want="daemon $TMP/snap/gnome/usr/bin/ibus-daemon --cache=refresh --address=unix:path=$TMP/real-home/.cache/ibus/dbus-ubuntu-desktop-session-1000-<PID> --panel disable --xim
IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session"
[ "$got" = "$want" ] || {
	printf 'FAIL: expected %q, got %q\n' "$want" "$got" >&2
	exit 1
}

printf 'PASS: GNOME Shell IBus daemon uses the shared address file and approved socket path\n'
