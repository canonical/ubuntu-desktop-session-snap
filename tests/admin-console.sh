#!/bin/bash
set -euo pipefail

# The host shell wrapper prints its identity/reminder only for an
# interactive session with no command arguments, and always forwards
# arguments to ssh.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT="$ROOT/scripts/usr/bin/admin-console"

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ -x "$SCRIPT" ] || fail "admin-console is missing or not executable: $SCRIPT"
command -v script >/dev/null 2>&1 ||
	fail "script(1) is required for the pseudo-terminal test"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat >"$tmp/bin/ssh" <<'EOF'
#!/bin/sh
printf 'FAKE_SSH_ARGS:'
printf ' <%s>' "$@"
printf '\n'
EOF
chmod +x "$tmp/bin/ssh"

export PATH="$tmp/bin:$PATH"

# A non-interactive command (even with a tty) gets no reminder.
out=$("$SCRIPT" echo hello 2>&1)
case "$out" in
*"Ubuntu Core Shell"*) fail "a command invocation printed the interactive reminder" ;;
esac
grep -qF '<echo> <hello>' <<<"$out" ||
	fail "admin-console did not forward command arguments to ssh"

# Piped stdin with no arguments gets no reminder.
out=$(printf 'echo piped\n' | "$SCRIPT" 2>&1)
case "$out" in
*"Ubuntu Core Shell"*) fail "piped input printed the interactive reminder" ;;
esac
grep -qF 'FAKE_SSH_ARGS:' <<<"$out" ||
	fail "piped invocation did not reach ssh"

# A real pseudo-terminal with no arguments prints the reminder once.
out=$(script -qec "$SCRIPT" /dev/null 2>&1)
grep -qF 'Ubuntu Core Shell' <<<"$out" ||
	fail "the interactive reminder title is missing"
grep -qF 'Changes here (especially with sudo) affect the whole device.' \
	<<<"$out" || fail "the interactive reminder warning is missing"
[ "$(grep -cF 'Ubuntu Core Shell' <<<"$out")" = 1 ] ||
	fail "the interactive reminder title was not printed exactly once"
grep -qF 'FAKE_SSH_ARGS:' <<<"$out" ||
	fail "interactive invocation did not reach ssh"

printf 'PASS: admin-console forwards arguments and prints the reminder only for interactive shells\n'
