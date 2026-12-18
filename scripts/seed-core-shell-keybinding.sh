#!/bin/sh
# Seed the hidden Ubuntu Core Shell shortcut into the user session's
# GSettings store. The custom keybinding is installed once per user so a
# later change or removal in Settings sticks. Existing custom bindings
# are preserved; all writes are read back before the one-shot marker is
# written (gsettings set can exit 0 on a failed dconf commit).
set -u

schema=org.gnome.settings-daemon.plugins.media-keys
rel=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/ubuntu-core-shell/
kb_schema=org.gnome.settings-daemon.plugins.media-keys.custom-keybinding
name=ubuntu-core-shell
binding='<Control><Alt><Shift>t'
instance=${SNAP_INSTANCE_NAME:-ubuntu-desktop-session}
command="/snap/$instance/current/core-shell"

state_home=${XDG_STATE_HOME:-${SNAP_USER_COMMON:-$HOME}/.local/state}
marker="$state_home/ubuntu-desktop-session/core-shell-keybinding"

log() {
	echo "core-shell: $*" >&2
}

mark() {
	mkdir -p "${marker%/*}" 2>/dev/null && : >"$marker" 2>/dev/null
}

if ! command -v gsettings >/dev/null 2>&1; then
	log "gsettings is not available; shortcut left unset"
	exit 0
fi

if [ -e "$marker" ]; then
	# Seeded before: the current binding is the user's choice.
	exit 0
fi

current=$(gsettings get "$schema" custom-keybindings 2>/dev/null) || {
	log "cannot read $schema custom-keybindings; shortcut left unset"
	exit 0
}

case "$current" in
*"$rel"*)
	mark
	exit 0
	;;
esac

case "$current" in
"@as []"|"[]") updated="['$rel']" ;;
\[*\]) updated="${current%]}, '$rel']" ;;
*)
	log "unexpected custom-keybindings value ($current); shortcut left unset"
	exit 0
	;;
esac

# Write the reloadable keys first, then publish the path in the list so
# gsd-media-keys picks up a complete binding.
gsettings set "$kb_schema:$rel" name "$name" >/dev/null 2>&1 || true
gsettings set "$kb_schema:$rel" command "$command" >/dev/null 2>&1 || true
gsettings set "$kb_schema:$rel" binding "$binding" >/dev/null 2>&1 || true

name_read=$(gsettings get "$kb_schema:$rel" name 2>/dev/null) || name_read=
command_read=$(gsettings get "$kb_schema:$rel" command 2>/dev/null) || command_read=
binding_read=$(gsettings get "$kb_schema:$rel" binding 2>/dev/null) || binding_read=
case "$name_read" in *"$name"*) ;; *) log "could not configure shortcut name; leaving unset"; exit 0 ;; esac
case "$command_read" in *"$command"*) ;; *) log "could not configure shortcut command; leaving unset"; exit 0 ;; esac
case "$binding_read" in *"$binding"*) ;; *) log "could not configure shortcut binding; leaving unset"; exit 0 ;; esac

gsettings set "$schema" custom-keybindings "$updated" >/dev/null 2>&1 || true
readback=$(gsettings get "$schema" custom-keybindings 2>/dev/null) || readback=
case "$readback" in
*"$rel"*)
	if mark; then
		log "installed Ubuntu Core Shell shortcut ($binding)"
	else
		log "shortcut installed but marker could not be written"
	fi
	;;
*)
	log "could not persist custom-keybindings; shortcut left unset"
	;;
esac
exit 0
