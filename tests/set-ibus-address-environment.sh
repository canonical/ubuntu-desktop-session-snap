#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/set-ibus-address-environment.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin"
cat > "$TMP/bin/gdbus" <<'EOF'
#!/bin/sh
printf 'gdbus %s\n' "$*" >> "$CALL_LOG"
EOF
chmod +x "$TMP/bin/gdbus"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

run_case() {
	local name=$1 session_class=$2 shell_mode=$3 cache_file=$4 want=$5
	local calls="$TMP/$name.calls"
	: > "$calls"
	env \
		PATH="$TMP/bin:$PATH" \
		CALL_LOG="$calls" \
		SNAP_REAL_HOME="$TMP/real-home" \
		XDG_SESSION_CLASS="$session_class" \
		GNOME_SHELL_SESSION_MODE="$shell_mode" \
		GTK_IM_MODULE=stale \
		GTK_IM_MODULE_FILE="$cache_file" \
		"$HELPER"

	local got
	got=$(cat "$calls")
	if [ "$got" != "$want" ]; then
		printf 'FAIL: %s: expected %q, got %q\n' "$name" "$want" "$got" >&2
		exit 1
	fi
}

[ -x "$HELPER" ] || fail "helper is missing or not executable: $HELPER"

uid=$(id -u)

# A readable cache must not be published: the path is snap-private, so
# systemd-launched clients (including other snaps) cannot open it and GTK
# would drop all loadable input methods. The IBus address and the pipewire
# runtime dir are shared instead.
mkdir -p "$TMP/common/.cache/gtk-3.0/3.0.0"
cache_file="$TMP/common/.cache/gtk-3.0/3.0.0/immodules.cache"
: > "$cache_file"
run_case normal-user-readable-cache user ubuntu "$cache_file" "gdbus call --session --dest org.freedesktop.systemd1 --object-path /org/freedesktop/systemd1 --method org.freedesktop.systemd1.Manager.UnsetAndSetEnvironment @as ['GTK_IM_MODULE','GTK_IM_MODULE_FILE'] ['IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session','PIPEWIRE_RUNTIME_DIR=/run/user/$uid/snap.pipewire']"
grep -Fq "PIPEWIRE_RUNTIME_DIR=/run/user/$uid/snap.pipewire" "$TMP/normal-user-readable-cache.calls" ||
	fail 'the pipewire runtime dir was not published to the user manager'
run_case cache-missing user ubuntu "$TMP/no-such-cache" "gdbus call --session --dest org.freedesktop.systemd1 --object-path /org/freedesktop/systemd1 --method org.freedesktop.systemd1.Manager.UnsetAndSetEnvironment @as ['GTK_IM_MODULE','GTK_IM_MODULE_FILE'] ['IBUS_ADDRESS_FILE=$TMP/real-home/.config/ibus/bus/ubuntu-desktop-session','PIPEWIRE_RUNTIME_DIR=/run/user/$uid/snap.pipewire']"
run_case gdm-greeter greeter gdm "$cache_file" ''
run_case user-non-ubuntu user gdm "$cache_file" ''

printf 'PASS: export the IBus address and pipewire runtime dir to the normal GNOME user manager\n'
