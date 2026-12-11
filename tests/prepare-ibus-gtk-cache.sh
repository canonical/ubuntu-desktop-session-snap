#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/prepare-ibus-gtk-cache.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

# The helper derives the multiarch triplet from SNAP_ARCH, so the fake
# query tool has to live under the matching directory and the expected
# module path has to use the same triplet.
write_query() {
	local triplet=$1
	local query="$TMP/snap/gnome-46-2404/usr/lib/$triplet/libgtk-3-0t64/gtk-query-immodules-3.0"
	mkdir -p "$(dirname "$query")"
	cat > "$query" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" > "$QUERY_ARGS"
if [ "${QUERY_MODE:-success}" = failure ]; then
	exit 1
fi
if [ "${QUERY_MODE:-success}" = invalid ]; then
	printf '%s\n' '"im-xim.so" "xim"'
	exit 0
fi
printf '%s\n' \
	'# GTK+ Input Method Modules file' \
	"\"$1\"" \
	'"ibus" "IBus (Intelligent Input Bus)" "ibus" "" "ja:ko:zh:*"'
EOF
	chmod +x "$query"
}

run_success() {
	local arch=$1 triplet=$2
	local module=/usr/lib/$triplet/gtk-3.0/3.0.0/immodules/im-ibus.so
	local common="$TMP/success-$arch"
	local cache="$common/.cache/gtk-3.0/3.0.0/immodules.cache"
	write_query "$triplet"
	QUERY_ARGS="$TMP/success-$arch-args" \
		SNAP_ARCH="$arch" \
		SNAP="$TMP/snap" \
		SNAP_USER_COMMON="$common" \
		"$HELPER"
	[ "$(cat "$TMP/success-$arch-args")" = "$module" ] ||
		fail "$arch: query tool received the wrong module path"
	grep -Fq '"ibus"' "$cache" || fail "$arch: generated cache does not register ibus"
	if find "$(dirname "$cache")" -maxdepth 1 -name 'immodules.cache.tmp.*' | grep -q .; then
		fail "$arch: temporary cache file was not cleaned up"
	fi
}

[ -x "$HELPER" ] || fail "cache helper is missing or not executable: $HELPER"

run_success amd64 x86_64-linux-gnu
run_success arm64 aarch64-linux-gnu

failure_common="$TMP/failure-common"
if QUERY_ARGS="$TMP/failure-args" \
	QUERY_MODE=failure \
	SNAP_ARCH=amd64 \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$failure_common" \
	"$HELPER" 2> "$TMP/failure.err"; then
	fail 'query failure unexpectedly succeeded'
fi
grep -Fq 'cannot query GTK IBus module' "$TMP/failure.err" ||
	fail 'query failure did not report the GTK module query error'
test ! -e "$failure_common/.cache/gtk-3.0/3.0.0/immodules.cache" ||
	fail 'query failure published an invalid cache'

invalid_common="$TMP/invalid-common"
if QUERY_ARGS="$TMP/invalid-args" \
	QUERY_MODE=invalid \
	SNAP_ARCH=amd64 \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$invalid_common" \
	"$HELPER" 2> "$TMP/invalid.err"; then
	fail 'cache without an ibus entry unexpectedly succeeded'
fi
grep -Fq 'GTK module query did not register ibus' "$TMP/invalid.err" ||
	fail 'invalid module output was not reported'
test ! -e "$invalid_common/.cache/gtk-3.0/3.0.0/immodules.cache" ||
	fail 'invalid cache was published'

if SNAP_ARCH=riscv64 \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$TMP/unsupported-common" \
	"$HELPER" 2> "$TMP/unsupported.err"; then
	fail 'unsupported architecture unexpectedly succeeded'
fi
grep -Fq 'unsupported architecture: riscv64' "$TMP/unsupported.err" ||
	fail 'unsupported architecture was not reported'

printf 'PASS: GTK IBus cache is validated, atomically published and arch-aware\n'
