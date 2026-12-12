#!/bin/bash
set -euo pipefail

# The myna-shell extension is only loaded by GNOME Shell when its uuid is
# in org.gnome.shell enabled-extensions. The session's GSettings stack is
# the snap-private dconf store, so run-gnome-shell.sh seeds the key before
# exec'ing the shell. This test drives the seeder against a fake gsettings
# and asserts the merge, the one-shot marker and the user opt-outs.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SEED="$ROOT/scripts/seed-myna-shell-extension.sh"
UUID=myna-shell@canonical.com

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$SEED" ] || fail "the seeder is missing: $SEED"
[ -x "$SEED" ] || fail "the seeder must be executable: $SEED"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/state" "$tmp/common"

# A gsettings stand-in: one file per key, and a log of every call so the
# test can assert what was (not) written.
cat >"$tmp/bin/gsettings" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GS_LOG"
case "$1" in
get)
	case "$3" in
	enabled-extensions)
		cat "$GS_ENABLED" 2>/dev/null || echo "@as []"
		;;
	disabled-extensions)
		[ "${GS_FAIL_DISABLED_READ:-0}" = 1 ] && exit 1
		cat "$GS_DISABLED" 2>/dev/null || echo "@as []"
		;;
	*) echo "@as []" ;;
	esac
	;;
set)
	case "$3" in
	enabled-extensions)
		# Simulate a dconf commit that never lands (gsettings set
		# exits 0 anyway).
		[ "${GS_FAIL_SET:-0}" = 1 ] && exit 0
		printf '%s\n' "$4" >"$GS_ENABLED"
		;;
	esac
	;;
esac
EOF
chmod +x "$tmp/bin/gsettings"

# run <enabled> <disabled> [fail-set] [marker] [fail-disabled-read]
run() {
	rm -rf "$tmp/state" "$tmp/common"
	mkdir -p "$tmp/state" "$tmp/common"
	printf '%s\n' "$1" >"$tmp/enabled"
	printf '%s\n' "$2" >"$tmp/disabled"
	if [ "${4:-0}" = 1 ]; then
		mkdir -p "$tmp/state/ubuntu-desktop-session"
		: >"$tmp/state/ubuntu-desktop-session/myna-shell-enabled"
	fi
	: >"$tmp/log"
	PATH="$tmp/bin:$PATH" \
		GS_LOG="$tmp/log" \
		GS_ENABLED="$tmp/enabled" \
		GS_DISABLED="$tmp/disabled" \
		GS_FAIL_SET="${3:-0}" \
		GS_FAIL_DISABLED_READ="${5:-0}" \
		XDG_STATE_HOME="$tmp/state" \
		SNAP_USER_COMMON="$tmp/common" \
		"$SEED" >"$tmp/out" 2>&1
}

marker="$tmp/state/ubuntu-desktop-session/myna-shell-enabled"

# 1. Empty list: the uuid is added and the marker records the offer.
run '@as []' '@as []'
grep -qF "set org.gnome.shell enabled-extensions ['$UUID']" "$tmp/log" ||
	fail "an empty enabled-extensions must become the single uuid"
grep -qF "$UUID" "$tmp/enabled" || fail "the uuid was not written"
[ -e "$marker" ] || fail "a successful seed must write the marker"
grep -qF "enabled $UUID" "$tmp/out" || fail "the seed must log the enablement"

# 2. Existing list (image defaults): the uuid is appended, not replaced.
run "['ubuntu-dock@ubuntu.com']" '@as []'
grep -qF "['ubuntu-dock@ubuntu.com', '$UUID']" "$tmp/enabled" ||
	fail "the uuid must be appended to the existing list"

# 3. Already enabled: no write at all, but the offer is recorded.
run "['$UUID']" '@as []'
! grep -q "^set " "$tmp/log" || fail "an enabled uuid must not be written again"
[ -e "$marker" ] || fail "an already-enabled uuid must still write the marker"

# 4. Seeded before (the user turned it off): leave the key alone.
run "['ubuntu-dock@ubuntu.com']" '@as []' 0 1
! grep -q "^set " "$tmp/log" || fail "the marker must stop a re-seed"

# 5. Explicit opt-out through disabled-extensions wins.
run "['ubuntu-dock@ubuntu.com']" "['$UUID']"
! grep -q "^set " "$tmp/log" || fail "disabled-extensions must not be overridden"
[ -e "$marker" ] || fail "the opt-out must be recorded as the user's decision"
grep -qF "disabled-extensions" "$tmp/out" || fail "the opt-out must be logged"

# 6. A failed dconf commit (set exits 0, value unchanged) writes no marker.
run '@as []' '@as []' 1
grep -qF "could not persist" "$tmp/out" ||
	fail "a failed read-back must be logged"
[ ! -e "$marker" ] || fail "a failed seed must not write the marker"

# 7. A failed disabled-extensions read fails CLOSED: without the opt-out
#    list, a user's "off" cannot be distinguished from a missing read, so
#    the extension stays disabled (and no marker records a seed that did
#    not happen).
run '@as []' '@as []' 0 0 1
grep -qF "cannot read org.gnome.shell disabled-extensions" "$tmp/out" ||
	fail "a failed disabled-extensions read must be logged"
! grep -q "^set " "$tmp/log" ||
	fail "a failed disabled-extensions read must not enable the extension"
[ ! -e "$marker" ] || fail "a failed disabled-extensions read must not write the marker"

printf 'PASS: the myna-shell seeder enables the uuid once, keeps user choices, fails closed and survives a failed dconf commit\n'
