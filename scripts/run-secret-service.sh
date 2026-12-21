#!/bin/sh
# libsecret treats any process with SNAP_NAME set as a sandboxed snap and
# switches to its file backend with a per-app portal master key. That
# store is not shared with the session keyring. Use the session's
# gnome-keyring Secret Service instead.
unset SNAP_NAME
exec "$SNAP/run.sh" "$@"
