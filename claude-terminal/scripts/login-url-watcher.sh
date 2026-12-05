#!/bin/bash
# login-url-watcher - background loop that spots GitHub Copilot's device login
# code in the 'copilot' tmux session and posts it as a Home Assistant
# persistent notification, then dismisses it once login succeeds.
#
# Why: the browser login can't work in the container (it waits for a callback
# on the container's localhost), so Copilot is logged in with a device code:
# open github.com/login/device and type the code. A notification puts both on
# the phone, including the Companion app, without reading them off the
# terminal.
#
# Adapted from Claude Terminal Pro's login URL watcher (itself from
# heytcass/home-assistant-addons 2.5.2/2.5.3, contributed by @heman22union).
# Started once from run.sh; cheap when idle, since it only polls a local
# tmux pane.

# The Supervisor names each installed add-on's container after its repository
# hash and slug, so an ID built from it lets two copies of this add-on run side
# by side without dismissing or replacing each other's notification.
default_notification_id() {
    local host="${1//[^A-Za-z0-9]/_}"
    echo "copilot_login${host:+_$host}"
}

NOTIFICATION_ID="${LOGIN_WATCHER_NOTIFICATION_ID:-$(default_notification_id "${HOSTNAME:-}")}"
POLL_INTERVAL="${LOGIN_WATCHER_POLL_INTERVAL:-3}"
SUPERVISOR_URL="${LOGIN_WATCHER_SUPERVISOR_URL:-http://supervisor}"
COPILOT_CONFIG="${LOGIN_WATCHER_COPILOT_CONFIG:-$HOME/.copilot/config.json}"
# GitHub device codes expire after 15 minutes
CODE_LIFETIME="${LOGIN_WATCHER_CODE_LIFETIME:-900}"

# The newest device login on the pane, as "<url> <code>", e.g.
# "https://github.com/login/device 2810-97EF". Copilot prints both on one
# line ("visit <url> and enter code <code>"); the code may also follow on one
# of the next lines when the line wraps or the UI draws it in a box.
extract_login() {
    tmux capture-pane -p -J -t copilot -S -500 2>/dev/null | awk '
        match($0, /https:\/\/[A-Za-z0-9.-]+\/login\/device/) {
            url = substr($0, RSTART, RLENGTH)
            rest = substr($0, RSTART + RLENGTH)
            pending = 4
            code = ""
            if (match(rest, /[0-9A-Z]{4}-[0-9A-Z]{4}/)) {
                code = substr(rest, RSTART, RLENGTH); pending = 0
                found = url " " code
            }
            next
        }
        pending > 0 {
            pending--
            if (match($0, /[0-9A-Z]{4}-[0-9A-Z]{4}/)) {
                found = url " " substr($0, RSTART, RLENGTH); pending = 0
            }
        }
        END { if (found != "") print found }
    '
}

# config.json is JSON with // comment lines; a login adds the account there
# (there is no system keyring in the container)
is_logged_in() {
    [ -f "$COPILOT_CONFIG" ] || return 1
    sed '/^[[:space:]]*\/\//d' "$COPILOT_CONFIG" 2>/dev/null \
        | jq -e '((.loggedInUsers // []) | length > 0) or (.lastLoggedInUser != null)' >/dev/null 2>&1
}

# Changes whenever config.json does. A checksum, so tokens stored there are
# never read into the script.
login_stamp() {
    if [ -f "$COPILOT_CONFIG" ]; then
        cksum < "$COPILOT_CONFIG" 2>/dev/null
    else
        echo none
    fi
}

call_service() {
    local service="$1" body="$2"
    curl -s -m 10 -X POST \
        -H "Authorization: Bearer ${SUPERVISOR_TOKEN:-}" \
        -H "Content-Type: application/json" \
        -d "$body" \
        "${SUPERVISOR_URL}/core/api/services/persistent_notification/${service}" >/dev/null 2>&1
}

notify() {
    local url="$1" code="$2"
    call_service create "$(jq -n --arg url "$url" --arg code "$code" --arg id "$NOTIFICATION_ID" '{
        title: "GitHub Copilot login",
        message: ("Open [" + ($url | sub("^https://"; "")) + "](" + $url + ") and enter this code:\n\n**" + $code + "**\n\nThe code works for 15 minutes. Then come back to Copilot Terminal Pro: Copilot continues by itself."),
        notification_id: $id
    }')"
}

dismiss() {
    call_service dismiss "$(jq -n --arg id "$NOTIFICATION_ID" '{notification_id: $id}')"
}

main() {
    # A code belongs to the copilot process that printed it, and HA
    # notifications outlive the add-on, so one left over from a previous
    # container is useless. Clear it before publishing current ones.
    dismiss

    # Every code already posted. Never cleared: a used code stays in
    # scrollback and must not be posted again. Each login prints a new code.
    #
    # Codes are looked for while logged in too: /login to switch account
    # prints one. The notification goes once config.json has changed and
    # holds a login, or when the code expires.
    local posted=" " notified=0 login url code stamp="" posted_at=0
    while true; do
        if tmux has-session -t copilot 2>/dev/null; then
            if [ "$notified" = "1" ]; then
                if [ "$(login_stamp)" != "$stamp" ] && is_logged_in; then
                    dismiss
                    notified=0
                    echo "Login complete; notification dismissed"
                elif [ $(($(date +%s) - posted_at)) -ge "$CODE_LIFETIME" ]; then
                    dismiss
                    notified=0
                    echo "Login code expired; notification dismissed"
                fi
            fi
            login=$(extract_login)
            if [ -n "$login" ] && [[ "$posted" != *" $login "* ]]; then
                url="${login% *}"
                code="${login##* }"
                notify "$url" "$code"
                posted="$posted$login "
                notified=1
                posted_at=$(date +%s)
                stamp=$(login_stamp)
                echo "Login code posted as a Home Assistant notification"
            fi
        fi
        sleep "$POLL_INTERVAL"
    done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi