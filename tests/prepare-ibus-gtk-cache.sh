#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/scripts/prepare-ibus-gtk-cache.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

query="$TMP/snap/gnome-46-2404/usr/lib/x86_64-linux-gnu/libgtk-3-0t64/gtk-query-immodules-3.0"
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
	'"/usr/lib/x86_64-linux-gnu/gtk-3.0/3.0.0/immodules/im-ibus.so"' \
	'"ibus" "IBus (Intelligent Input Bus)" "ibus" "" "ja:ko:zh:*"'
EOF
chmod +x "$query"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -x "$HELPER" ] || fail "cache helper is missing or not executable: $HELPER"

module=/usr/lib/x86_64-linux-gnu/gtk-3.0/3.0.0/immodules/im-ibus.so
cache="$TMP/common/.cache/gtk-3.0/3.0.0/immodules.cache"
QUERY_ARGS="$TMP/success-args" \
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$TMP/common" \
	"$HELPER"
[ "$(cat "$TMP/success-args")" = "$module" ] || fail 'query tool received the wrong module path'
grep -Fq '"ibus"' "$cache" || fail 'generated cache does not register ibus'
if find "$(dirname "$cache")" -maxdepth 1 -name 'immodules.cache.tmp.*' | grep -q .; then
	fail 'temporary cache file was not cleaned up'
fi

failure_common="$TMP/failure-common"
if QUERY_ARGS="$TMP/failure-args" \
	QUERY_MODE=failure \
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
	SNAP="$TMP/snap" \
	SNAP_USER_COMMON="$invalid_common" \
	"$HELPER" 2> "$TMP/invalid.err"; then
	fail 'cache without an ibus entry unexpectedly succeeded'
fi
grep -Fq 'GTK module query did not register ibus' "$TMP/invalid.err" ||
	fail 'invalid module output was not reported'
test ! -e "$invalid_common/.cache/gtk-3.0/3.0.0/immodules.cache" ||
	fail 'invalid cache was published'

printf 'PASS: GTK IBus cache is validated and atomically published\n'
