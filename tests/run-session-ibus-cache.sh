#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
RUN_SESSION="$ROOT/scripts/run-session.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/snap/usr/bin" "$TMP/snap/common/.cache/gtk-3.0/3.0.0" "$TMP/home"
for script in fontconfig-env.sh gdk-pixbuf-env.sh; do
	cat > "$TMP/snap/$script" <<'EOF'
:
EOF
	chmod +x "$TMP/snap/$script"
done
cat > "$TMP/snap/ensure-x11-dir.sh" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$TMP/snap/ensure-x11-dir.sh"
cat > "$TMP/snap/prepare-ibus-gtk-cache.sh" <<'EOF'
#!/bin/sh
if [ "${PREPARE_MODE:-success}" = fail ]; then
	exit 1
fi
/bin/mkdir -p "$SNAP_USER_COMMON/.cache/gtk-3.0/3.0.0"
: > "$SNAP_USER_COMMON/.cache/gtk-3.0/3.0.0/immodules.cache"
EOF
cat > "$TMP/snap/set-ibus-address-environment.sh" <<'EOF'
#!/bin/sh
printf 'manager GTK_IM_MODULE=%s\nmanager GTK_IM_MODULE_FILE=%s\nmanager IBUS_ADDRESS_FILE=%s\n' \
	"${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" \
	"$SNAP_REAL_HOME/.config/ibus/bus/ubuntu-desktop-session" >> "$CALL_LOG"
EOF
cat > "$TMP/snap/usr/bin/gnome-session" <<'EOF'
#!/bin/sh
printf 'gnome-session GTK_IM_MODULE=%s\ngnome-session GTK_IM_MODULE_FILE=%s\ngnome-session IBUS_ADDRESS_FILE=%s\nargs %s\n' \
	"${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" "${IBUS_ADDRESS_FILE:-}" "$*" >> "$CALL_LOG"
EOF
cat > "$TMP/bin/id" <<'EOF'
#!/bin/sh
if [ "${1:-}" = -u ]; then
	printf '1000\n'
else
	exec /usr/bin/id "$@"
fi
EOF
cat > "$TMP/bin/xdg-user-dirs-update" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$TMP/bin/mkdir" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$TMP/bin/chmod" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$TMP/snap/prepare-ibus-gtk-cache.sh" "$TMP/snap/set-ibus-address-environment.sh" \
	"$TMP/snap/usr/bin/gnome-session" "$TMP/bin/id" "$TMP/bin/xdg-user-dirs-update" \
	"$TMP/bin/mkdir" "$TMP/bin/chmod"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

run_case() {
	local name=$1 mode=$2
	local calls="$TMP/$name.calls"
	: > "$calls"
	env \
		PATH="$TMP/bin:$PATH" \
		HOME="$TMP/home" \
		SNAP="$TMP/snap" \
		SNAP_REAL_HOME="$TMP/home" \
		SNAP_USER_COMMON="$TMP/snap/common" \
		XDG_RUNTIME_DIR="$TMP/runtime" \
		XDG_SESSION_CLASS=user \
		CALL_LOG="$calls" \
		PREPARE_MODE="$mode" \
		GTK_IM_MODULE=stale \
		GTK_IM_MODULE_FILE="$TMP/stale-cache" \
		"$RUN_SESSION" >/dev/null 2>"$TMP/$name.err"

	local manager_module manager_file session_module session_file
	manager_module=$(sed -n 's/^manager GTK_IM_MODULE=//p' "$calls")
	manager_file=$(sed -n 's/^manager GTK_IM_MODULE_FILE=//p' "$calls")
	session_module=$(sed -n 's/^gnome-session GTK_IM_MODULE=//p' "$calls")
	session_file=$(sed -n 's/^gnome-session GTK_IM_MODULE_FILE=//p' "$calls")
	for value in "$manager_module" "$manager_file" "$session_module" "$session_file"; do
		[ -z "$value" ] || {
			cat "$calls" >&2
			fail "$name: a GTK input-method variable was published"
		}
	done
	grep -Fq "IBUS_ADDRESS_FILE=$TMP/home/.config/ibus/bus/ubuntu-desktop-session" "$calls" ||
		fail "$name: shared IBus address was not preserved"
	grep -Fq 'args --session=ubuntu' "$calls" || fail "$name: GNOME session was not started"
}

run_case cache-ready success
grep -Fq 'GTK IBus module cache unavailable' "$TMP/cache-ready.err" &&
	fail 'cache-ready: cache warning was logged unexpectedly'
test -r "$TMP/snap/common/.cache/gtk-3.0/3.0.0/immodules.cache" ||
	fail 'cache-ready: the module cache was not generated'
grep -Fq 'immodules.cache' "$TMP/cache-ready.calls" &&
	fail 'cache-ready: manager/session received the snap-private cache path'

run_case cache-failed fail
grep -Fq 'GTK IBus module cache unavailable; keeping the default GTK input method' "$TMP/cache-failed.err" ||
	fail 'cache-failed: missing warning for GTK fallback'

printf 'PASS: session generates the GTK IBus cache without exporting it\n'
