#!/bin/sh
# Launcher for gnome-control-center.
#
# An OpenVPN profile refers to its CA, certificate and key files by
# path. The importer and the editor copy every file a profile refers to
# (including certificates embedded in the .ovpn) into files under
# NM_CERT_PATH, and NetworkManager (root, in its own snap) has to read
# them when the connection is activated. $SNAP_COMMON is shared with
# that snap through the vpn-creds content interface, and
# NetworkManager's profile gets a read rule for this snap's view of it,
# so point NM_CERT_PATH at a private per-user directory inside it:
# libnm then writes the copies there and records those same paths in
# the profile, which the daemon can read.
#
# The directory is 0700 and the files 0600, so other users cannot read
# them; the parent is made sticky and world-writable by the configure
# hook so each user can create their own subdirectory.
set -eu

uid=$(id -u)
creds_dir="$SNAP_COMMON/vpn-creds/$uid"

if ! mkdir -p "$creds_dir" 2>/dev/null ||
	! chmod 700 "$creds_dir" 2>/dev/null; then
	# Somebody else owns the entry with our uid as its name (the
	# parent is sticky but world-writable, so any user can create
	# entries). Leave NM_CERT_PATH unset: imports then fail with a
	# permission error instead of writing certificates into a
	# directory we do not control.
	echo "vpn-creds: cannot use $creds_dir" >&2
else
	export NM_CERT_PATH="$creds_dir"
fi

# Use the session's gnome-keyring Secret Service instead of libsecret's
# snap file backend, so Remote Desktop credentials are shared with the
# user daemon.
unset SNAP_NAME

exec "$SNAP/run.sh" /usr/bin/gnome-control-center "$@"
