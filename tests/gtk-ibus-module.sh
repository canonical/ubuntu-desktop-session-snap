#!/bin/sh
set -eu

module=/usr/lib/x86_64-linux-gnu/gtk-3.0/3.0.0/immodules/im-ibus.so
query="$SNAP/gnome-46-2404/usr/lib/x86_64-linux-gnu/libgtk-3-0t64/gtk-query-immodules-3.0"

if [ ! -r "$module" ]; then
	echo "FAIL: GTK IBus module is not readable at $module" >&2
	exit 1
fi
if [ ! -x "$query" ]; then
	echo "FAIL: gtk-query-immodules is not executable at $query" >&2
	exit 1
fi

output=$("$query" "$module") || {
	echo "FAIL: gtk-query-immodules could not load $module" >&2
	exit 1
}
printf '%s\n' "$output" | grep -F '"ibus"' >/dev/null || {
	echo 'FAIL: GTK module query did not register the ibus module' >&2
	exit 1
}

printf 'PASS: GTK registered the confined IBus input module\n'
