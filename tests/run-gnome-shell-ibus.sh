#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/run-gnome-shell.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/snap"
cat > "$TMP/snap/run.sh" <<'EOF'
#!/bin/sh
printf 'IBUS_ADDRESS_FILE=%s\nGTK_IM_MODULE=%s\nGTK_IM_MODULE_FILE=%s\nXDG_CACHE_HOME=%s\nXDG_CONFIG_HOME=%s\nXDG_DATA_HOME=%s\nXDG_STATE_HOME=%s\nPATH=%s\nrun.sh %s\n' \
	"${IBUS_ADDRESS_FILE:-}" "${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" \
	"${XDG_CACHE_HOME:-}" "${XDG_CONFIG_HOME:-}" "${XDG_DATA_HOME:-}" "${XDG_STATE_HOME:-}" \
	"$PATH" "$*" >> "$CALL_LOG"
EOF
chmod +x "$TMP/snap/run.sh"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

run_case() {
	local name=$1 session_class=$2 shell_mode=$3 gtk_module=$4 gtk_file=$5 args=$6 want=$7
	local calls="$TMP/$name.calls"
	: > "$calls"
	env \
		SNAP="$TMP/snap" \
		SNAP_REAL_HOME="$TMP/real-home" \
		PATH="/usr/bin:/bin" \
		CALL_LOG="$calls" \
		XDG_SESSION_CLASS="$session_class" \
		GNOME_SHELL_SESSION_MODE="$shell_mode" \
		XDG_CACHE_HOME="$TMP/session-common/.cache" \
		XDG_CONFIG_HOME="$TMP/session-common/.config" \
		XDG_DATA_HOME="$TMP/session-common/.local/share" \
		XDG_STATE_HOME="$TMP/session-common/.local/state" \
		GTK_IM_MODULE="$gtk_module" \
		GTK_IM_MODULE_FILE="$gtk_file" \
		"$HELPER" $args

	local got
	got=$(cat "$calls")
	if [ "$got" != "$want" ]; then
		printf 'FAIL: %s: expected %q, got %q\n' "$name" "$want" "$got" >&2
		exit 1
	fi
}

[ -x "$HELPER" ] || fail "wrapper is missing or not executable: $HELPER"

# The shell does not use the GTK IM module (St UI, IBus integration through
# GI), so the wrapper must not set or read the snap-private GTK cache; run.sh
# supplies it to the snap's own GTK apps. The shell is also the external-app
# launcher, so the snap-wide private XDG dirs must be cleared in a normal
# user session; the greeter has no external-app launch path and keeps them.
mkdir -p "$TMP/cache-dir"
: > "$TMP/cache-dir/immodules.cache"
run_case normal-user user ubuntu '' '' '--mode=ubuntu' \
	"IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session
GTK_IM_MODULE=
GTK_IM_MODULE_FILE=
XDG_CACHE_HOME=
XDG_CONFIG_HOME=
XDG_DATA_HOME=
XDG_STATE_HOME=
PATH=$TMP/snap/ibus-bin:/usr/bin:/bin
run.sh /usr/bin/gnome-shell --mode=ubuntu"
run_case gdm-greeter greeter gdm ibus "$TMP/cache-dir/immodules.cache" '--mode=gdm --no-x11' \
	"IBUS_ADDRESS_FILE=
GTK_IM_MODULE=ibus
GTK_IM_MODULE_FILE=$TMP/cache-dir/immodules.cache
XDG_CACHE_HOME=$TMP/session-common/.cache
XDG_CONFIG_HOME=$TMP/session-common/.config
XDG_DATA_HOME=$TMP/session-common/.local/share
XDG_STATE_HOME=$TMP/session-common/.local/state
PATH=/usr/bin:/bin
run.sh /usr/bin/gnome-shell --mode=gdm --no-x11"

printf 'PASS: GNOME Shell uses the shared IBus address only in a normal user session\n'
