#!/bin/sh

# Systemd D-Bus activation does not inherit IBUS_ADDRESS from ibus-daemon.
# Prefer the address the session published in IBUS_ADDRESS_FILE (the flat
# file written by the session's ibus-daemon wrapper); fall back to IBus's
# standard per-display file so a session without the published address
# still works.
if [ -z "${IBUS_ADDRESS:-}" ] && [ -n "${IBUS_ADDRESS_FILE:-}" ] && [ -r "$IBUS_ADDRESS_FILE" ]; then
	IBUS_ADDRESS=$(sed -n 's/^IBUS_ADDRESS=//p' "$IBUS_ADDRESS_FILE")
fi
if [ -z "${IBUS_ADDRESS:-}" ]; then
	display=${WAYLAND_DISPLAY:-${DISPLAY:-}}
	display=${display##*/}
	if [ -n "$display" ] && [ -r /etc/machine-id ]; then
		IFS= read -r machine_id < /etc/machine-id
		bus_file="${XDG_CONFIG_HOME:-$HOME/.config}/ibus/bus/${machine_id}-unix-${display}"
		if [ -r "$bus_file" ]; then
			IBUS_ADDRESS=$(sed -n 's/^IBUS_ADDRESS=//p' "$bus_file")
		fi
	fi
fi

if [ -z "${IBUS_ADDRESS:-}" ]; then
	echo "Unable to locate the IBus address for display ${display:-<unset>}" >&2
	exit 1
fi

export IBUS_ADDRESS
exec "$SNAP/run.sh" /usr/libexec/ibus-portal
