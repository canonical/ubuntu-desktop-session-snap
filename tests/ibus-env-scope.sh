#!/bin/bash
set -euo pipefail

# The session snap's private dirs (SNAP_USER_COMMON) hold the GTK IBus module
# cache and the snap-wide XDG cache/config/data/state dirs. Exporting them to
# the gnome-session environment (or publishing them to the systemd user
# manager) makes GTK 3 apps in other snaps fall back to builtin input methods,
# and makes their GLib caches/config point at paths they cannot read. This
# test proves the cache is generated for the session snap's own apps but never
# leaves it, and that the shell (the external-app launcher) clears the private
# XDG dirs for itself and its children.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
RUN_SESSION="$ROOT/scripts/run-session.sh"
RUN="$ROOT/scripts/run.sh"
RUN_GNOME_SHELL="$ROOT/scripts/run-gnome-shell.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/snap/usr/bin" "$TMP/home" "$TMP/apps"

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
cat > "$TMP/snap/prepare-ibus-gtk-cache.sh" <<'EOF'
#!/bin/sh
/bin/mkdir -p "$SNAP_USER_COMMON/.cache/gtk-3.0/3.0.0"
: > "$SNAP_USER_COMMON/.cache/gtk-3.0/3.0.0/immodules.cache"
EOF
cat > "$TMP/snap/set-ibus-address-environment.sh" <<'EOF'
#!/bin/sh
printf 'manager GTK_IM_MODULE=%s GTK_IM_MODULE_FILE=%s IBUS_ADDRESS_FILE=%s\n' \
	"${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" \
	"$SNAP_REAL_HOME/.config/ibus/bus/ubuntu-desktop-session" >> "$CALL_LOG"
EOF
cat > "$TMP/snap/usr/bin/gnome-session" <<'EOF'
#!/bin/sh
env > "$SESSION_ENV"
printf 'gnome-session GTK_IM_MODULE=%s GTK_IM_MODULE_FILE=%s\n' \
	"${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" >> "$CALL_LOG"
if [ -n "${EXTERNAL_APP:-}" ]; then
	"$EXTERNAL_APP" >> "$CALL_LOG" 2>&1 || exit 1
fi
EOF
# Model an app launched from the session: it inherits the session
# environment and must not see this snap's private GTK module cache path.
cat > "$TMP/apps/external" <<'EOF'
#!/bin/sh
printf 'external GTK_IM_MODULE=%s GTK_IM_MODULE_FILE=%s\n' \
	"${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}"
if env | grep -Fq "$SNAP_USER_COMMON/.cache/gtk-3.0"; then
	echo 'external app saw the session-snap GTK cache path'
	exit 1
fi
EOF
cat > "$TMP/apps/session-gtk-app" <<'EOF'
#!/bin/sh
printf 'app GTK_IM_MODULE=%s\napp GTK_IM_MODULE_FILE=%s\n' \
	"${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}"
EOF
# Model an app launched by the shell (the external-app launcher): it must not
# inherit the session snap's private XDG dirs or GTK module cache path.
cat > "$TMP/apps/shell-child" <<'EOF'
#!/bin/sh
env > "$CHILD_ENV"
status=0
for var in XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME; do
	eval "value=\${$var:-}"
	case "$value" in
	"$SNAP_USER_COMMON"/*)
		echo "shell child saw $var=$value"
		status=1
		;;
	esac
done
if env | grep -Fq "$SNAP_USER_COMMON/.cache/gtk-3.0"; then
	echo 'shell child saw the session-snap GTK cache path'
	status=1
fi
exit "$status"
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
chmod +x "$TMP/snap/ensure-x11-dir.sh" "$TMP/snap/prepare-ibus-gtk-cache.sh" \
	"$TMP/snap/set-ibus-address-environment.sh" "$TMP/snap/usr/bin/gnome-session" \
	"$TMP/apps/external" "$TMP/apps/session-gtk-app" "$TMP/apps/shell-child" \
	"$TMP/bin/id" "$TMP/bin/xdg-user-dirs-update" "$TMP/bin/mkdir" "$TMP/bin/chmod"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

cache="$TMP/common/.cache/gtk-3.0/3.0.0/immodules.cache"
xdg_cache="$TMP/common/.cache"
xdg_config="$TMP/common/.config"
xdg_data="$TMP/common/.local/share"
xdg_state="$TMP/common/.local/state"

# 1. The session environment (and a fake app launched from it) must not
#    receive the GTK input-method variables, even when the cache is readable
#    and stale values were inherited. The session snap's own manager keeps its
#    private XDG dirs; only the shell wrapper clears them for external apps.
session_calls="$TMP/session.calls"
: > "$session_calls"
env \
	PATH="$TMP/bin:$PATH" \
	HOME="$TMP/home" \
	SNAP="$TMP/snap" \
	SNAP_REAL_HOME="$TMP/home" \
	SNAP_USER_COMMON="$TMP/common" \
	XDG_RUNTIME_DIR="$TMP/runtime" \
	XDG_SESSION_CLASS=user \
	GNOME_SHELL_SESSION_MODE=ubuntu \
	XDG_CACHE_HOME="$xdg_cache" \
	XDG_CONFIG_HOME="$xdg_config" \
	XDG_DATA_HOME="$xdg_data" \
	XDG_STATE_HOME="$xdg_state" \
	CALL_LOG="$session_calls" \
	SESSION_ENV="$TMP/session.env" \
	EXTERNAL_APP="$TMP/apps/external" \
	GTK_IM_MODULE=stale \
	GTK_IM_MODULE_FILE="$TMP/stale-cache" \
	"$RUN_SESSION" >/dev/null 2>"$TMP/session.err"

test -r "$cache" || fail 'run-session.sh did not generate the module cache'
grep -Eq '^GTK_IM_MODULE=' "$TMP/session.env" &&
	fail 'the gnome-session environment contains GTK_IM_MODULE'
grep -Eq '^GTK_IM_MODULE_FILE=' "$TMP/session.env" &&
	fail 'the gnome-session environment contains GTK_IM_MODULE_FILE'
grep -Fq "$TMP/common/.cache/gtk-3.0" "$TMP/session.env" &&
	fail 'the gnome-session environment contains the private cache path'
grep -Fq 'external app saw the session-snap GTK cache path' "$session_calls" &&
	fail 'an app launched from the session sees the private cache path'
grep -Fq "IBUS_ADDRESS_FILE=$TMP/home/.config/ibus/bus/ubuntu-desktop-session" "$session_calls" ||
	fail 'the shared IBus address was not preserved'
for var in XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME; do
	grep -Eq "^$var=" "$TMP/session.env" ||
		fail "the session manager lost the session snap's $var"
done

# 2. run.sh gives the cache to this snap's own GTK apps when it is readable.
app_calls="$TMP/app.calls"
: > "$app_calls"
env \
	PATH="$TMP/bin:$PATH" \
	HOME="$TMP/home" \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$TMP/common" \
	XDG_RUNTIME_DIR="$TMP/runtime" \
	XDG_CACHE_HOME="$xdg_cache" \
	XDG_CONFIG_HOME="$xdg_config" \
	XDG_DATA_HOME="$xdg_data" \
	XDG_STATE_HOME="$xdg_state" \
	CALL_LOG="$app_calls" \
	"$RUN" "$TMP/apps/session-gtk-app" >> "$app_calls"
grep -Fxq 'app GTK_IM_MODULE=ibus' "$app_calls" ||
	fail 'run.sh did not enable the GTK IBus module for a session app'
grep -Fxq "app GTK_IM_MODULE_FILE=$cache" "$app_calls" ||
	fail 'run.sh did not pass the module cache to a session app'

# 2b. gnome-shell is not a GTK app and launches other snaps' apps as
#     children, so run.sh must not hand it the cache either.
mkdir -p "$TMP/snap/gnome/usr/bin"
cp "$TMP/apps/session-gtk-app" "$TMP/snap/gnome/usr/bin/gnome-shell"
chmod +x "$TMP/snap/gnome/usr/bin/gnome-shell"
shell_calls="$TMP/shell.calls"
: > "$shell_calls"
env \
	PATH="$TMP/bin:$PATH" \
	HOME="$TMP/home" \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$TMP/common" \
	XDG_RUNTIME_DIR="$TMP/runtime" \
	XDG_CACHE_HOME="$xdg_cache" \
	XDG_CONFIG_HOME="$xdg_config" \
	XDG_DATA_HOME="$xdg_data" \
	XDG_STATE_HOME="$xdg_state" \
	CALL_LOG="$shell_calls" \
	"$RUN" /usr/bin/gnome-shell >> "$shell_calls"
grep -Fxq 'app GTK_IM_MODULE=' "$shell_calls" ||
	fail 'run.sh handed the GTK IBus module to gnome-shell'
grep -Fxq 'app GTK_IM_MODULE_FILE=' "$shell_calls" ||
	fail 'run.sh handed the module cache path to gnome-shell'

# 3. Without a cache (greeter/wizard) run.sh leaves GTK's default alone.
empty_calls="$TMP/empty.calls"
: > "$empty_calls"
env \
	PATH="$TMP/bin:$PATH" \
	HOME="$TMP/home" \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$TMP/empty-common" \
	XDG_RUNTIME_DIR="$TMP/runtime" \
	XDG_CACHE_HOME="$TMP/empty-common/.cache" \
	XDG_CONFIG_HOME="$TMP/empty-common/.config" \
	XDG_DATA_HOME="$TMP/empty-common/.local/share" \
	XDG_STATE_HOME="$TMP/empty-common/.local/state" \
	CALL_LOG="$empty_calls" \
	GTK_IM_MODULE= \
	GTK_IM_MODULE_FILE= \
	"$RUN" "$TMP/apps/session-gtk-app" >> "$empty_calls"
grep -Fxq 'app GTK_IM_MODULE=' "$empty_calls" ||
	fail 'run.sh enabled IBus without a readable module cache'
grep -Fxq 'app GTK_IM_MODULE_FILE=' "$empty_calls" ||
	fail 'run.sh passed a module cache path that does not exist'

# 4. The shell is the external-app launcher: run-gnome-shell.sh must clear the
#    session snap's private XDG dirs, and the child it launches must see
#    neither those dirs nor the private GTK module cache.
cp "$RUN" "$TMP/snap/run.sh"
chmod +x "$TMP/snap/run.sh"
cat > "$TMP/snap/gnome/usr/bin/gnome-shell" <<'EOF'
#!/bin/sh
env > "$SHELL_ENV"
printf 'shell IBUS_ADDRESS_FILE=%s\nshell GTK_IM_MODULE=%s\nshell GTK_IM_MODULE_FILE=%s\n' \
	"${IBUS_ADDRESS_FILE:-}" "${GTK_IM_MODULE:-}" "${GTK_IM_MODULE_FILE:-}" >> "$CALL_LOG"
"$SHELL_CHILD" >> "$CALL_LOG" 2>&1 || exit 1
EOF
chmod +x "$TMP/snap/gnome/usr/bin/gnome-shell"
chain_calls="$TMP/shell-chain.calls"
: > "$chain_calls"
if ! env \
	PATH="$TMP/bin:$PATH" \
	HOME="$TMP/home" \
	SNAP="$TMP/snap" \
	SNAP_REAL_HOME="$TMP/home" \
	SNAP_USER_COMMON="$TMP/common" \
	XDG_RUNTIME_DIR="$TMP/runtime" \
	XDG_SESSION_CLASS=user \
	GNOME_SHELL_SESSION_MODE=ubuntu \
	XDG_CACHE_HOME="$xdg_cache" \
	XDG_CONFIG_HOME="$xdg_config" \
	XDG_DATA_HOME="$xdg_data" \
	XDG_STATE_HOME="$xdg_state" \
	CALL_LOG="$chain_calls" \
	SHELL_ENV="$TMP/shell.env" \
	CHILD_ENV="$TMP/shell-child.env" \
	SHELL_CHILD="$TMP/apps/shell-child" \
	"$RUN_GNOME_SHELL" --mode=ubuntu >> "$chain_calls" 2>&1; then
	cat "$chain_calls" >&2
	fail 'run-gnome-shell.sh failed: a shell-launched app saw the session snap private dirs'
fi

for var in XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME; do
	grep -Eq "^$var=" "$TMP/shell.env" &&
		fail "the shell environment contains the session snap's $var"
	grep -Eq "^$var=" "$TMP/shell-child.env" &&
		fail "a shell-launched app contains the session snap's $var"
done
grep -Fq 'shell child saw XDG_' "$chain_calls" &&
	fail 'a shell-launched app saw a session-snap XDG dir'
grep -Fq 'shell child saw the session-snap GTK cache path' "$chain_calls" &&
	fail 'a shell-launched app saw the session-snap GTK cache path'
grep -Eq '^shell GTK_IM_MODULE(_FILE)?=.' "$chain_calls" &&
	fail 'run.sh handed the GTK cache to the shell'
grep -Fq "shell IBUS_ADDRESS_FILE=$TMP/home/.config/ibus/bus/ubuntu-desktop-session" "$chain_calls" ||
	fail 'the shell did not receive the shared IBus address'
grep -Eq '^IBUS_ADDRESS_FILE=' "$TMP/shell-child.env" ||
	fail 'the shell child did not inherit the shared IBus address'

printf 'PASS: the GTK IBus module cache stays inside the session snap\n'
