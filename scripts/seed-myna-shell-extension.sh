#!/bin/sh
# Enable the myna-shell GNOME Shell extension for the normal Ubuntu
# session.
#
# The extension ships in this snap under
# usr/share/gnome-shell/extensions/myna-shell@canonical.com, which is on
# the shell's XDG_DATA_DIRS ($SNAP/usr/share). Being installed is not
# enough: GNOME Shell only loads a non-session-mode extension when its
# uuid is in org.gnome.shell enabled-extensions (js/ui/extensionSystem.js
# merges the session mode's list with this key). The Ubuntu session mode
# in the gnome-desktop-runtime content snap cannot be extended from here
# (its modes/ubuntu.json is read from the read-only content mount), so
# the uuid is seeded into the key instead.
#
# The seed must run in THIS environment: the session's GSettings stack is
# the snap-private dconf database (GSETTINGS_BACKEND=dconf,
# XDG_CONFIG_HOME=$SNAP_USER_COMMON/.config) served by this snap's
# dconf-service app. The host's ~/.config/dconf is a different store, and
# a confined app cannot write it.
#
# Why not a gschema override: GSETTINGS_SCHEMA_DIR (the content snap's
# schemas) replaces the system schema directories for every session app,
# so an override shipped in this snap is not part of the schema source
# the shell loads. Copying the runtime's org.gnome.shell schema here to
# add one default would shadow every other key of the schema and pin it
# to this snap's copy.
#
# The seed is one-shot per user: the marker records that the extension
# was offered, so a later "off" in the Extensions app (which writes
# enabled-extensions without the uuid) sticks. An explicit entry in
# org.gnome.shell disabled-extensions also wins, and is treated as the
# user's decision.
#
# gsettings set exits 0 even when the dconf commit fails (see
# docs/gdm-graphical-session.md), so every write is read back before the
# marker is written. A failed seed is retried at the next login and never
# blocks the shell: this script always exits 0.
set -u

uuid=myna-shell@canonical.com
schema=org.gnome.shell
key=enabled-extensions

state_home=${XDG_STATE_HOME:-${SNAP_USER_COMMON:-$HOME}/.local/state}
marker="$state_home/ubuntu-desktop-session/myna-shell-enabled"

log() {
	echo "myna-shell: $*" >&2
}

# No `timeout` wrapper: the base's rust-coreutils multi-call binary at
# /usr/lib/cargo/bin/coreutils is not executable under the shell's
# profile (verified live: an AppArmor exec denial aborted the whole
# seed), and a healthy dconf answers immediately. The caller detaches
# this script so a dead dconf-service's D-Bus timeout cannot delay the
# shell.
gs() {
	gsettings "$@"
}

mark() {
	mkdir -p "${marker%/*}" 2>/dev/null && : >"$marker" 2>/dev/null
}

if ! command -v gsettings >/dev/null 2>&1; then
	log "gsettings is not available; extension left disabled"
	exit 0
fi

current=$(gs get "$schema" "$key" 2>/dev/null) || {
	log "cannot read $schema $key; extension left disabled"
	exit 0
}

case "$current" in
*"'$uuid'"*)
	# Already enabled (image default, or a seed from an earlier login).
	# Record the offer so a later user "off" is not overridden.
	mark
	exit 0
	;;
esac

if [ -e "$marker" ]; then
	# Seeded before: the current value is the user's choice.
	exit 0
fi

disabled=$(gs get "$schema" disabled-extensions 2>/dev/null) || {
	# Fail closed: without the opt-out list a user's "off" cannot be
	# distinguished from a missing read, so leave the extension disabled
	# and retry at the next login (no marker is written).
	log "cannot read $schema disabled-extensions; extension left disabled"
	exit 0
}
case "$disabled" in
*"'$uuid'"*)
	log "extension is listed in disabled-extensions; leaving it disabled"
	mark
	exit 0
	;;
esac

case "$current" in
"@as []"|"[]") updated="['$uuid']" ;;
\[*\]) updated="${current%]}, '$uuid']" ;;
*)
	log "unexpected $key value ($current); extension left disabled"
	exit 0
	;;
esac

gs set "$schema" "$key" "$updated" 2>/dev/null || true

readback=$(gs get "$schema" "$key" 2>/dev/null) || readback=
case "$readback" in
*"'$uuid'"*)
	if mark; then
		log "enabled $uuid"
	else
		log "enabled $uuid (marker not written; will re-check next login)"
	fi
	;;
*)
	log "could not persist $uuid in $key; retrying next login"
	;;
esac

exit 0
