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
for arg do
	case "$arg" in
	--address=unix:path=*)
		socket=${arg#--address=unix:path=}
		if [ -e "$socket" ]; then
			echo "address already in use: $socket" >&2
			exit 1
		fi
		;;
	esac
done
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

got=$(sed -E 's/(dbus-)[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}/\1<UUID>/' "$calls")
want="daemon $TMP/snap/gnome/usr/bin/ibus-daemon --cache=refresh --address=unix:path=$TMP/real-home/.cache/ibus/dbus-<UUID> --panel disable --xim
IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session"
[ "$got" = "$want" ] || {
	printf 'FAIL: expected %q, got %q\n' "$want" "$got" >&2
	exit 1
}

mkdir -p "$TMP/real-home/.cache/ibus"
CALL_LOG="$calls" \
PATH="$TMP/bin:$PATH" \
SNAP="$TMP/snap" \
SNAP_REAL_HOME="$TMP/real-home" \
TEST_UID=1000 \
HELPER="$HELPER" \
STALE_PATH_FILE="$TMP/stale-path" \
	sh -c '
		stale="$SNAP_REAL_HOME/.cache/ibus/dbus-ubuntu-desktop-session-$TEST_UID-$$"
		printf "%s\n" "$stale" > "$STALE_PATH_FILE"
		python3 -c "import socket, sys; s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.close()" "$stale"
		exec "$HELPER" --panel disable --xim
	' || fail "stale socket from an earlier boot prevented IBus from starting"

[ -S "$(cat "$TMP/stale-path")" ] || fail "the stale socket was removed"
first=$(sed -n '1s/.*--address=unix:path=\([^ ]*\).*/\1/p' "$calls")
second=$(sed -n '3s/.*--address=unix:path=\([^ ]*\).*/\1/p' "$calls")
[ "$first" != "$second" ] || fail "daemon starts reused the same socket path"

printf 'PASS: GNOME Shell IBus daemon uses the shared address file and approved socket path\n'
