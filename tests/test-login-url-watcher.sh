#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
    echo "FAIL (login watcher): $*" >&2
    exit 1
}

# shellcheck source=../claude-terminal/scripts/login-url-watcher.sh
source "$repo_root/claude-terminal/scripts/login-url-watcher.sh"

# Each installed copy of the add-on gets its own notification, from the
# container hostname the Supervisor gives it
[ "$(default_notification_id a0d7b954-copilot-terminal-pro)" = copilot_login_a0d7b954_copilot_terminal_pro ] || \
    fail "notification ID from the hostname, got: $(default_notification_id a0d7b954-copilot-terminal-pro)"
[ "$(default_notification_id 5c53de3b-copilot-terminal-pro)" != "$(default_notification_id a0d7b954-copilot-terminal-pro)" ] || \
    fail "two installed copies must not share a notification ID"
[ "$(default_notification_id '')" = copilot_login ] || fail "no hostname keeps the plain ID"

pane="$tmp_dir/pane"
calls="$tmp_dir/calls"
: > "$calls"
tmux() {
    case "$1" in
        has-session) return 0 ;;
        capture-pane) cat "$pane" ;;
    esac
}
# Record which service was called, and the code for a create
curl() {
    local body="" url="" arg
    while [ $# -gt 0 ]; do
        arg="$1"; shift
        case "$arg" in
            -d) body="$1"; shift ;;
            http*) url="$arg" ;;
        esac
    done
    if [[ "$url" == */create ]]; then
        printf 'create %s %s\n' \
            "$(printf '%s' "$body" | jq -r '.message' | grep -o 'https://[^)]*' | head -1)" \
            "$(printf '%s' "$body" | jq -r '.message' | grep -o '\*\*[^*]*\*\*' | tr -d '*')" >> "$calls"
    else
        printf 'dismiss\n' >> "$calls"
    fi
}

# What `copilot login --device-code` prints (Copilot CLI 1.0.121)
cat > "$pane" << 'PANE'
To authenticate, visit https://github.com/login/device and enter code 2810-97EF
Waiting for authorization...
Failed to open browser. Please visit https://github.com/login/device and enter the code 2810-97EF manually.
PANE
[ "$(extract_login)" = "https://github.com/login/device 2810-97EF" ] || fail "device code not found: $(extract_login)"

# The code on a following line, inside the UI's border; the newest login wins
cat > "$pane" << 'PANE'
To authenticate, visit https://github.com/login/device and enter code AAAA-1111
 │ Open https://github.com/login/device and enter the code:      │
 │                                                               │
 │   BC2D-9E0F                                                   │
PANE
[ "$(extract_login)" = "https://github.com/login/device BC2D-9E0F" ] || fail "code on the next line: $(extract_login)"

# GitHub Enterprise Cloud with data residency has its own host
printf 'visit https://example.ghe.com/login/device and enter code 1A2B-3C4D\n' > "$pane"
[ "$(extract_login)" = "https://example.ghe.com/login/device 1A2B-3C4D" ] || fail "ghe.com host: $(extract_login)"

# A link without a code (or a code far below it) is not a login to post
printf 'Docs: https://github.com/login/device\n\n\n\n\n\nBuild 1234-ABCD\n' > "$pane"
[ -z "$(extract_login)" ] || fail "a code far from the link must not count: $(extract_login)"
printf 'nothing to see here\n' > "$pane"
[ -z "$(extract_login)" ] || fail "no login should give empty output"

# config.json has // comment lines; a login adds the account
COPILOT_CONFIG="$tmp_dir/config.json"
printf '// User settings belong in settings.json.\n// This file is managed automatically.\n{\n  "trustedFolders": ["/config"]\n}\n' > "$COPILOT_CONFIG"
! is_logged_in || fail "no account in config.json means logged out"
printf '// managed\n{"trustedFolders": [], "loggedInUsers": [{"host": "https://github.com", "login": "octocat"}], "lastLoggedInUser": {"host": "https://github.com", "login": "octocat"}}\n' > "$COPILOT_CONFIG"
is_logged_in || fail "an account in config.json (after the comments) means logged in"

# A login: the code is posted, and dismissed once config.json gains the
# account. Then a new login (switching account) posts its new code.
printf '// managed\n{"trustedFolders": ["/config"]}\n' > "$COPILOT_CONFIG"
printf 'To authenticate, visit https://github.com/login/device and enter code 2810-97EF\n' > "$pane"
step=0
sleep() {
    step=$((step + 1))
    case "$step" in
        1) ;;
        2) printf '// managed\n{"trustedFolders": ["/config"], "loggedInUsers": [{"login": "a"}]}\n' > "$COPILOT_CONFIG" ;;
        3) ;;
        4) printf 'visit https://github.com/login/device and enter code 7777-AAAA\n' >> "$pane" ;;
        5) exit 0 ;;
    esac
}
( main >/dev/null )

expected="dismiss
create https://github.com/login/device 2810-97EF
dismiss
create https://github.com/login/device 7777-AAAA"
[ "$(cat "$calls")" = "$expected" ] || fail "unexpected service calls:
$(cat "$calls")
expected:
$expected"

# A code nobody uses goes when it expires (15 minutes), and is not posted again
: > "$calls"
printf '// managed\n{}\n' > "$COPILOT_CONFIG"
printf 'visit https://github.com/login/device and enter code 5555-BBBB\n' > "$pane"
clock=1000
date() { echo "$clock"; }
step=0
sleep() {
    step=$((step + 1))
    case "$step" in
        1) clock=$((clock + 600)) ;;
        2) clock=$((clock + 400)) ;;
        3) ;;
        4) exit 0 ;;
    esac
}
( main >/dev/null )
unset -f date

expected="dismiss
create https://github.com/login/device 5555-BBBB
dismiss"
[ "$(cat "$calls")" = "$expected" ] || fail "expired code, unexpected service calls:
$(cat "$calls")
expected:
$expected"

echo "Login watcher regression suite passed"