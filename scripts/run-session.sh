#!/bin/sh

# If xdg-user-dirs-update exists in $PATH, run it
if command -v xdg-user-dirs-update >/dev/null; then
  xdg-user-dirs-update
fi

# T53: the full /tmp/.X11-unix self-heal (see ensure-x11-dir.sh for the
# why: the dir lives in the snap's shared private tmp and the previous
# session may have left it foreign-owned, which makes the user session's
# mutter SIGABRT). This is the early pass before gnome-session spawns
# anything; the session's compositor re-runs the heal via run.sh's
# gnome-shell branch, and the ensure-x11-dir oneshot service is the
# boot-time root pass. The old bare `mkdir -p` + `chmod 01777` pair
# silently no-oped/EPERM'd on a foreign-owned dir (chmod by a non-owner
# is denied regardless of sticky) -- exactly the pre-T53 failure path.
"$SNAP/ensure-x11-dir.sh" || true
# .ICE-unix has no observed cross-uid failure (libICE does not run
# mutter's ownership check); keep the legacy creation.
mkdir -p /tmp/.ICE-unix
chmod 01777 /tmp/.ICE-unix

# Create the runtime directory
mkdir -p --mode=700 $XDG_RUNTIME_DIR

. "$SNAP/fontconfig-env.sh" || exit 1
. "$SNAP/gdk-pixbuf-env.sh" || exit 1

# T46: resolve the pulse socket that exists (see scripts/run.sh for
# the full rationale: the conventional path is only bound/hardlinked in
# real user sessions; greeter/wizard sessions have the snap-private
# socket only).
_pulse_uid=`id -u`
if [ -S "/run/user/$_pulse_uid/pulse/native" ]; then
	export PULSE_SERVER=unix:/run/user/$_pulse_uid/pulse/native
else
	export PULSE_SERVER=unix:/run/user/$_pulse_uid/snap.pipewire/pulse/native
fi
export GNOME_SHELL_SESSION_MODE=ubuntu
export XDG_CURRENT_DESKTOP=ubuntu:GNOME

# Generate GTK's IBus module cache from the gnome-46 content snap before any
# GTK client starts. The cache lives in this snap's private SNAP_USER_COMMON,
# which other snaps cannot read (the home interface denies ~/snap/** and
# hidden directories), and GTK 3 falls back to builtin modules only when it
# cannot open the file. Do NOT export GTK_IM_MODULE_FILE here: it would be
# inherited by every process in the session and break the input methods of
# external GTK 3 snaps. The session's own GTK apps get it from run.sh.
cache_file="$SNAP_USER_COMMON/.cache/gtk-3.0/3.0.0/immodules.cache"
if ! "$SNAP/prepare-ibus-gtk-cache.sh" >/dev/null || [ ! -r "$cache_file" ]; then
	echo "GTK IBus module cache unavailable; keeping the default GTK input method" >&2
fi
# Clear values inherited from the caller (for example a systemd user manager
# that still has the variables published by an older session snap).
unset GTK_IM_MODULE GTK_IM_MODULE_FILE

# Publish the IBus address path to the user manager so systemd-launched
# clients (for example gnome-terminal-server) join GNOME Shell's IBus daemon.
"$SNAP/set-ibus-address-environment.sh" >/dev/null

if ! grep "^snap$" $HOME/.hidden 2>&1 > /dev/null; then
  echo "snap" >> $HOME/.hidden
fi

exec "$SNAP/usr/bin/gnome-session" --session=ubuntu
