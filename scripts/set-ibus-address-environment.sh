#!/bin/sh
set -eu

[ "${XDG_SESSION_CLASS:-}" = user ] || exit 0
[ "${GNOME_SHELL_SESSION_MODE:-}" = ubuntu ] || exit 0

# Keep the GTK input-method variables in the unset list to clean up values
# published by older session snaps, but never publish them: the module cache
# is snap-private and systemd-launched clients (including other snaps) cannot
# read it, which would make GTK drop all loadable input methods.
#
# Publish the IBus address and the host PipeWire runtime dir. The pipewire
# snap binds its sockets in /run/user/<uid>/ itself (pipewire-0,
# pipewire-0-manager, pulse/native), which snapped clients such as Myna need:
# they inherit the user-manager environment but their own snap-private
# XDG_RUNTIME_DIR hides the socket. The session snap's own apps point
# PIPEWIRE_RUNTIME_DIR at the same host path per app; this value is for
# external snapped clients.
unset_values="'GTK_IM_MODULE','GTK_IM_MODULE_FILE'"
set_values="'IBUS_ADDRESS_FILE=$SNAP_REAL_HOME/.config/ibus/bus/ubuntu-desktop-session','PIPEWIRE_RUNTIME_DIR=/run/user/$(id -u)'"

exec gdbus call \
	--session \
	--dest org.freedesktop.systemd1 \
	--object-path /org/freedesktop/systemd1 \
	--method org.freedesktop.systemd1.Manager.UnsetAndSetEnvironment \
	"@as [$unset_values]" \
	"[$set_values]"
