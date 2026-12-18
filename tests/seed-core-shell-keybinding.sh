#!/bin/bash
set -euo pipefail

# The hidden Ubuntu Core Shell shortcut is seeded once per user into the
# session's GSettings store. The test drives the seeder against a fake
# gsettings and checks the merge, stable command path, read-back and
# one-shot marker.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SEED="$ROOT/scripts/seed-core-shell-keybinding.sh"
REL=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/ubuntu-core-shell/
CMD=/snap/ubuntu-desktop-session/current/core-shell

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -f "$SEED" ] || fail "the seeder is missing: $SEED"
[ -x "$SEED" ] || fail "the seeder must be executable: $SEED"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/state" "$tmp/common"

cat >"$tmp/bin/gsettings" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GS_LOG"
case "$1" in
get)
	case "$2" in
	org.gnome.settings-daemon.plugins.media-keys)
		[ "${GS_FAIL_LIST_READ:-0}" = 1 ] && exit 1
		cat "$GS_LIST"
		;;
	*.custom-keybinding:*)
		if [ "${GS_FAIL_CHILD:-0}" = 1 ]; then
			echo "''"
			exit 0
		fi
		case "$3" in
		name) file=$GS_NAME_FILE ;;
		command) file=$GS_COMMAND_FILE ;;
		binding) file=$GS_BINDING_FILE ;;
		esac
		printf "'%s'\n" "$(cat "$file")"
		;;
	esac
	;;
set)
	case "$2" in
	org.gnome.settings-daemon.plugins.media-keys)
		[ "${GS_FAIL_SET:-0}" = 1 ] && exit 0
		printf '%s\n' "$4" >"$GS_LIST"
		;;
	*.custom-keybinding:*)
		case "$3" in
		name) file=$GS_NAME_FILE ;;
		command) file=$GS_COMMAND_FILE ;;
		binding) file=$GS_BINDING_FILE ;;
		esac
		printf '%s\n' "$4" >"$file"
		;;
	esac
	;;
esac
EOF
chmod +x "$tmp/bin/gsettings"

run() {
	rm -rf "$tmp/state" "$tmp/common"
	mkdir -p "$tmp/state" "$tmp/common"
	printf '%s\n' "$1" >"$tmp/list"
	rm -f "$tmp/child_name" "$tmp/child_command" "$tmp/child_binding"
	if [ "${3:-0}" = 1 ]; then
		mkdir -p "$tmp/state/ubuntu-desktop-session"
		: >"$tmp/state/ubuntu-desktop-session/core-shell-keybinding"
	fi
	: >"$tmp/log"
	PATH="$tmp/bin:$PATH" \
		GS_LOG="$tmp/log" \
		GS_LIST="$tmp/list" \
		GS_NAME_FILE="$tmp/child_name" \
		GS_COMMAND_FILE="$tmp/child_command" \
		GS_BINDING_FILE="$tmp/child_binding" \
		GS_FAIL_SET="${2:-0}" \
		GS_FAIL_CHILD="${4:-0}" \
		GS_FAIL_LIST_READ="${5:-0}" \
		XDG_STATE_HOME="$tmp/state" \
		SNAP_USER_COMMON="$tmp/common" \
		SNAP_INSTANCE_NAME=ubuntu-desktop-session \
		"$SEED" >"$tmp/out" 2>&1
}

marker="$tmp/state/ubuntu-desktop-session/core-shell-keybinding"

# 1. Empty list: keys and the list entry are written, then marked.
run '@as []'
grep -qF "set org.gnome.settings-daemon.plugins.media-keys custom-keybindings ['$REL']" \
	"$tmp/log" || fail "an empty custom-keybindings list was not populated"
grep -qx 'ubuntu-core-shell' "$tmp/child_name" ||
	fail "the shortcut name was not written"
grep -qx "$CMD" "$tmp/child_command" ||
	fail "the shortcut command is not the stable current revision path"
grep -qx '<Control><Alt><Shift>t' "$tmp/child_binding" ||
	fail "the shortcut binding is not Ctrl+Alt+Shift+T"
[ -e "$marker" ] || fail "a successful seed must write the one-shot marker"
grep -qF "installed Ubuntu Core Shell shortcut" "$tmp/out" ||
	fail "the seed must log the installed shortcut"

# 2. Existing custom bindings are preserved and the new path is appended.
run "['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/']"
grep -qF "['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/', '$REL']" \
	"$tmp/list" || fail "the shortcut path must be appended to existing bindings"

# 3. Already listed: no writes, marker recorded.
run "['$REL']"
! grep -q '^set ' "$tmp/log" || fail "an existing shortcut entry must not be rewritten"
[ -e "$marker" ] || fail "an existing shortcut entry must record the offer"

# 4. A marker means the user's later choice is left alone.
run '@as []' 0 1
! grep -q '^set ' "$tmp/log" ||
	fail "the marker must stop a re-seed after the user changed the shortcut"

# 5. A custom-keybindings write that never lands writes no marker.
run '@as []' 1
grep -qF "could not persist custom-keybindings" "$tmp/out" ||
	fail "a failed list read-back must be logged"
[ ! -e "$marker" ] || fail "a failed seed must not write the marker"

# 6. A child key read-back failure aborts before publishing the path.
run '@as []' 0 0 1
grep -qF "could not configure shortcut" "$tmp/out" ||
	fail "a failed child-key read-back must be logged"
! grep -q "custom-keybindings \[" "$tmp/log" ||
	fail "a failed child-key write must not publish the shortcut path"
[ ! -e "$marker" ] || fail "a failed child-key write must not write the marker"

# 7. A failed initial list read leaves no changes and no marker.
run '@as []' 0 0 0 1
grep -qF "cannot read org.gnome.settings-daemon.plugins.media-keys custom-keybindings" \
	"$tmp/out" || fail "a failed initial read must be logged"
! grep -q '^set ' "$tmp/log" ||
	fail "a failed initial read must not write settings"
[ ! -e "$marker" ] || fail "a failed initial read must not write the marker"

printf 'PASS: the Ubuntu Core Shell keybinding seeder preserves bindings, checks read-back and keeps user choices\n'
