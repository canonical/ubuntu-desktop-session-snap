#!/bin/sh
set -eu

normal_user=false
greeter=false
for arg do
	case "$arg" in
	--mode=ubuntu)
		normal_user=true
		;;
	--mode=gdm)
			greeter=true
			;;
	esac
done

if [ "$greeter" = false ] && {
	[ "$normal_user" = true ] ||
	[ "${XDG_SESSION_CLASS:-}" = user ] ||
	[ "${GNOME_SHELL_SESSION_MODE:-}" = ubuntu ]
}; then
	# The shell's UI is St and its IBus integration goes through GI
	# (IBusManager over D-Bus), not the GTK IM module, so the shell does not
	# need the snap-private GTK module cache. Do not set or inspect the GTK
	# input-method variables here: run.sh supplies them to the snap's own GTK
	# apps, and relying on them in the shell would leak the snap-private path
	# to processes the shell spawns.
	export IBUS_ADDRESS_FILE="$SNAP_REAL_HOME/.config/ibus/bus/ubuntu-desktop-session"
	export PATH="$SNAP/ibus-bin:$PATH"

	# The shell is the session's main launcher for other snaps' apps, and
	# snap run preserves the environment. The snap-wide environment points
	# XDG_CACHE_HOME, XDG_CONFIG_HOME, XDG_DATA_HOME and XDG_STATE_HOME at
	# this snap's private SNAP_USER_COMMON, which other snaps cannot read.
	# Clear them so the shell and the apps it spawns fall back to their own
	# homes instead of the session snap's private cache/config dirs.
	unset XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME
fi

exec "$SNAP/run.sh" /usr/bin/gnome-shell "$@"
