#!/bin/sh
# Launcher for system-config-printer's session D-Bus service
# (org.fedoraproject.Config.Printing). GNOME Control Center's Printers
# panel calls GetBestDrivers and GroupPhysicalDevices on this service when
# adding a printer. The script and its Python modules ship in the
# gnome-desktop-runtime content snap, so point PYTHONPATH at the runtime's
# Python stdlib and dist-packages, and CUPSHELPERS_XMLDIR at the runtime's
# cupshelpers data (cupshelpers otherwise only checks the compiled-in
# /etc/cupshelpers), before running it headlessly.
set -eu

python_libdir=
for dir in "$SNAP"/gnome/usr/lib/python3.*; do
	[ -d "$dir/lib-dynload" ] || continue
	python_libdir=$dir
done
if [ -z "$python_libdir" ]; then
	python_libdir="$SNAP/gnome/usr/lib/python3.14"
fi

PYTHONPATH="$SNAP/gnome/usr/lib/python3/dist-packages:$python_libdir:$python_libdir/lib-dynload${PYTHONPATH:+:$PYTHONPATH}"
export PYTHONPATH

CUPSHELPERS_XMLDIR="$SNAP/gnome/etc/cupshelpers"
export CUPSHELPERS_XMLDIR

exec "$SNAP/gnome/usr/bin/python3" \
	"$SNAP/gnome/usr/share/system-config-printer/scp-dbus-service.py" "$@"
