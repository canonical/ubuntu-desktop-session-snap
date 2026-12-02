#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/run-gnome-shell.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/snap"
cat > "$TMP/snap/run.sh" <<'EOF'
#!/bin/sh
printf 'IBUS_ADDRESS_FILE=%s\nGTK_IM_MODULE=%s\nGTK_IM_MODULE_FILE=%s\nPATH=%s\nrun.sh %s\n' \
	"${IBUS_ADDRESS_FILE:-}" "${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" "$PATH" "$*" >> "$CALL_LOG"
EOF
chmod +x "$TMP/snap/run.sh"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

run_case() {
	local name=$1 session_class=$2 shell_mode=$3 cache_file=$4 stale_gtk=$5 args=$6 want=$7
	local calls="$TMP/$name.calls"
	: > "$calls"
	env \
		SNAP="$TMP/snap" \
		SNAP_REAL_HOME="$TMP/real-home" \
		PATH="/usr/bin:/bin" \
		CALL_LOG="$calls" \
		XDG_SESSION_CLASS="$session_class" \
		GNOME_SHELL_SESSION_MODE="$shell_mode" \
		GTK_IM_MODULE_FILE="$cache_file" \
		GTK_IM_MODULE="$stale_gtk" \
		"$HELPER" $args

	local got
	got=$(cat "$calls")
	if [ "$got" != "$want" ]; then
		printf 'FAIL: %s: expected %q, got %q\n' "$name" "$want" "$got" >&2
		exit 1
	fi
}

[ -x "$HELPER" ] || fail "wrapper is missing or not executable: $HELPER"

mkdir -p "$TMP/cache-dir"
: > "$TMP/cache-dir/immodules.cache"
run_case normal-user user ubuntu "$TMP/cache-dir/immodules.cache" '' '--mode=ubuntu' \
	"IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session
GTK_IM_MODULE=ibus
GTK_IM_MODULE_FILE=$TMP/cache-dir/immodules.cache
PATH=$TMP/snap/ibus-bin:/usr/bin:/bin
run.sh /usr/bin/gnome-shell --mode=ubuntu"
run_case normal-user-no-cache user ubuntu "$TMP/no-such-cache" ibus '--mode=ubuntu' \
	"IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session
GTK_IM_MODULE=
GTK_IM_MODULE_FILE=
PATH=$TMP/snap/ibus-bin:/usr/bin:/bin
run.sh /usr/bin/gnome-shell --mode=ubuntu"
run_case gdm-greeter greeter gdm "$TMP/cache-dir/immodules.cache" ibus '--mode=gdm --no-x11' \
	"IBUS_ADDRESS_FILE=
GTK_IM_MODULE=ibus
GTK_IM_MODULE_FILE=$TMP/cache-dir/immodules.cache
PATH=/usr/bin:/bin
run.sh /usr/bin/gnome-shell --mode=gdm --no-x11"

printf 'PASS: GNOME Shell uses the shared IBus address only in a normal user session\n'
