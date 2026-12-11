#!/bin/sh
set -eu

# The snap is built for amd64 and arm64; the GTK module and its query tool
# live under the matching multiarch triplet. Derive it from $SNAP_ARCH
# (snapd always sets it inside the snap) and fall back to uname for runs
# outside a snap.
arch="${SNAP_ARCH:-$(uname -m)}"
case "$arch" in
	amd64|x86_64) triplet=x86_64-linux-gnu ;;
	arm64|aarch64) triplet=aarch64-linux-gnu ;;
	*)
		echo "unsupported architecture: $arch" >&2
		exit 1
		;;
esac

query="$SNAP/gnome-46-2404/usr/lib/$triplet/libgtk-3-0t64/gtk-query-immodules-3.0"
module=/usr/lib/$triplet/gtk-3.0/3.0.0/immodules/im-ibus.so
cache_dir="$SNAP_USER_COMMON/.cache/gtk-3.0/3.0.0"
cache_file="$cache_dir/immodules.cache"
tmp="$cache_file.tmp.$$"

cleanup() {
	rm -f "$tmp"
}
trap cleanup EXIT HUP INT TERM

mkdir -p "$cache_dir"
if ! output=$("$query" "$module"); then
	echo "cannot query GTK IBus module" >&2
	exit 1
fi
if ! printf '%s\n' "$output" | grep -Fq '"ibus"'; then
	echo "GTK module query did not register ibus" >&2
	exit 1
fi

printf '%s\n' "$output" > "$tmp"
chmod 0644 "$tmp"
mv -f "$tmp" "$cache_file"
trap - EXIT HUP INT TERM
