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
	export IBUS_ADDRESS_FILE="$SNAP_REAL_HOME/.config/ibus/bus/ubuntu-desktop-session"
	if [ -n "${GTK_IM_MODULE_FILE:-}" ] && [ -r "$GTK_IM_MODULE_FILE" ]; then
		export GTK_IM_MODULE=ibus
	else
		unset GTK_IM_MODULE GTK_IM_MODULE_FILE
	fi
	export PATH="$SNAP/ibus-bin:$PATH"
fi

exec "$SNAP/run.sh" /usr/bin/gnome-shell "$@"
