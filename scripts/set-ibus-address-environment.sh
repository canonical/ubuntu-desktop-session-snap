#!/bin/sh
set -eu

[ "${XDG_SESSION_CLASS:-}" = user ] || exit 0
[ "${GNOME_SHELL_SESSION_MODE:-}" = ubuntu ] || exit 0

unset_values="'GTK_IM_MODULE','GTK_IM_MODULE_FILE'"
set_values="'IBUS_ADDRESS_FILE=$SNAP_REAL_HOME/.config/ibus/bus/ubuntu-desktop-session'"
if [ -n "${GTK_IM_MODULE_FILE:-}" ] && [ -r "$GTK_IM_MODULE_FILE" ]; then
	set_values="$set_values,'GTK_IM_MODULE=ibus','GTK_IM_MODULE_FILE=$GTK_IM_MODULE_FILE'"
fi

exec gdbus call \
	--session \
	--dest org.freedesktop.systemd1 \
	--object-path /org/freedesktop/systemd1 \
	--method org.freedesktop.systemd1.Manager.UnsetAndSetEnvironment \
	"@as [$unset_values]" \
	"[$set_values]"
