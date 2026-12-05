#!/bin/bash

# Copilot Session Picker - Interactive menu for choosing the GitHub Copilot
# session type: new, continue, resume, custom flags, login, gh login, shell

# Copilot flags from run.sh (COPILOT_FLAGS). Shell text: launches eval it
# once, so quoting in copilot_extra_args survives.
get_copilot_flags() {
    local flags="${COPILOT_FLAGS-}"
    if [ -z "${COPILOT_FLAGS+set}" ]; then
        flags="--add-dir /data/uploads"
    fi
    if [[ "$flags" == *"--allow-all"* ]]; then
        echo "⚠️  Copilot runs with --allow-all (no permission prompts)" >&2
    fi
    echo "$flags"
}

copilot_bin() {
    echo "${COPILOT_BIN:-/usr/local/bin/copilot}"
}

# Copilot puts the terminal in raw mode and turns on extended keyboard
# reporting. If it dies without undoing that (crash, OOM, kill), the menu
# can't see Enter and nothing echoes, so it looks frozen (#32, #36).
reset_terminal() {
    [ -t 0 ] || return 0
    stty sane 2>/dev/null
    # Keyboard protocols (kitty, modifyOtherKeys), bracketed paste, focus
    # events, mouse tracking, alternate screen; then show the cursor again
    printf '\033[<u\033[>4;0m\033[?2004l\033[?1004l\033[?1000l\033[?1002l\033[?1003l\033[?1006l\033[?1049l\033[?25h'
}

# The box and the full menu labels need 64 columns. A phone shows about 45,
# where they wrap into a broken frame, so narrow terminals get a short form.
PICKER_WIDE_COLS=64

# Width of the terminal on stdin. stty, not tput: the image has no ncurses
# tools. Not a terminal (or no answer): assume 80.
term_cols() {
    local size cols
    size=$(stty size 2>/dev/null) || size=''
    cols=${size#* }
    case "$cols" in
        ''|*[!0-9]*|0) cols=80 ;;
    esac
    echo "$cols"
}

is_narrow() {
    [ "$(term_cols)" -lt "$PICKER_WIDE_COLS" ]
}

show_banner() {
    reset_terminal
    clear
    if is_narrow; then
        local rule
        rule=$(printf '%*s' "$(term_cols)" '' | sed 's/ /═/g')
        echo "🤖 Copilot Terminal · Session Picker"
        echo "$rule"
        echo ""
        return
    fi
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║                  🤖 Copilot Terminal Pro                     ║"
    echo "║                   Interactive Session Picker                 ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""
}

# `copilot update` is pointless with copilot_auto_update off: launches then
# ignore downloaded versions and run the one in the image.
is_update_available() {
    [ "${COPILOT_AUTO_UPDATE:-}" != "false" ]
}

# Menu item numbers shift depending on whether the update option is shown,
# so both the menu display and the choice handling read from these.
compute_menu_numbers() {
    if is_update_available; then
        NUM_UPDATE=8
        NUM_BASH=9
        NUM_EXIT=10
    else
        NUM_UPDATE=""
        NUM_BASH=8
        NUM_EXIT=9
    fi
}

# "GitHub Copilot CLI 1.0.121." -> "1.0.121"
get_installed_version() {
    local bin
    bin=$(copilot_bin)
    [ -x "$bin" ] || return 0
    "$bin" --version 2>/dev/null | awk 'NR==1 {v=$NF; sub(/\.$/, "", v); print v}'
}

show_menu() {
    local ver
    ver=$(get_installed_version)

    # 🔧, not ⚙️: ⚙️ (with the emoji selector) is one cell wide in some
    # terminals and two in others, so no spacing after it looks right everywhere
    if is_narrow; then
        echo "Copilot CLI: ${ver:-unknown}"
        echo ""
        echo "Choose a session:"
        echo ""
        echo "  1) 🆕 New session (default)"
        echo "  2) ⏩ Continue last session"
        echo "  3) 📋 Resume a session"
        echo "  4) 🔧 Custom command (manual flags)"
        echo "  5) 🔐 Copilot login (device code)"
        echo "  6) 🐙 GitHub CLI login"
        echo "  7) 🧠 Choose model, then start"
        if is_update_available; then
            echo "  ${NUM_UPDATE}) 🔄 Update Copilot CLI"
        fi
        echo "  ${NUM_BASH}) 🐚 Bash shell"
        echo "  ${NUM_EXIT}) ❌ Exit"
        echo ""
        return
    fi

    echo "GitHub Copilot CLI version: ${ver:-unknown}"
    echo ""
    echo "Choose your Copilot session type:"
    echo ""
    echo "  1) 🆕 New interactive session (default)"
    echo "  2) ⏩ Continue most recent session (--continue)"
    echo "  3) 📋 Resume from session list (--resume)"
    echo "  4) 🔧 Custom Copilot command (manual flags)"
    echo "  5) 🔐 Copilot login (device code)"
    echo "  6) 🐙 GitHub CLI login (gh auth)"
    echo "  7) 🧠 Choose a model, then start a session (/model)"
    if is_update_available; then
        echo "  ${NUM_UPDATE}) 🔄 Update Copilot CLI (copilot update)"
    fi
    echo "  ${NUM_BASH}) 🐚 Drop to bash shell"
    echo "  ${NUM_EXIT}) ❌ Exit"
    echo ""
}

show_prompt() {
    printf "Enter your choice [1-%s] (default: 1): " "$NUM_EXIT"
}

get_user_choice() {
    local choice cols now status
    # Send prompt to stderr to avoid capturing it with the return value
    show_prompt >&2
    # The menu is often drawn before anyone is watching: at start-up the
    # session has tmux's default 80 columns until a browser attaches. Redraw
    # when the width changes. Typed text waits in the terminal's line buffer
    # until Enter, so a redraw doesn't lose it.
    cols=$(term_cols)
    while :; do
        if read -r -t 1 choice; then
            break
        else
            status=$?
        fi
        # Not a timeout (end of input): fall through to the default
        [ "$status" -gt 128 ] || break
        now=$(term_cols)
        if [ "$now" != "$cols" ]; then
            cols=$now
            { show_banner; show_menu; show_prompt; } >&2
        fi
    done

    # Default to 1 if empty
    if [ -z "$choice" ]; then
        choice=1
    fi

    # Trim whitespace and return only the choice
    choice=$(echo "$choice" | tr -d '[:space:]')
    echo "$choice"
}

pause_for_menu() {
    printf "Press Enter to return to menu..." >&2
    read -r
}

# run_copilot <mode flags>: the mode goes last, since --resume takes an
# optional value and must not swallow the next option
run_copilot() {
    local bin flags
    bin=$(copilot_bin)
    if [ ! -x "$bin" ]; then
        echo "❌ GitHub Copilot CLI is not installed in this image."
        echo "   Rebuild or update the add-on to install it."
        pause_for_menu
        return 0
    fi
    flags=$(get_copilot_flags)
    if [ -z "${COPILOT_GITHUB_TOKEN:-}" ]; then
        echo "Not logged in yet? Use option 5, or type /login in Copilot and pick a device code."
    fi
    sleep 1
    eval "\"\$bin\" $flags $1"
    # Returns here when Copilot exits, loop in main() shows menu again
}

launch_copilot_new() {
    echo "🚀 Starting new Copilot session..."
    run_copilot ""
}

launch_copilot_continue() {
    echo "⏩ Continuing most recent session..."
    run_copilot "--continue"
}

launch_copilot_resume() {
    echo "📋 Opening session list for selection..."
    run_copilot "--resume"
}

# -i runs /model as the first prompt, so the session opens in the model list.
# The choice is for this session only (/config model sets the default).
launch_copilot_model() {
    echo "🧠 Opening the model list..."
    run_copilot "-i /model"
}

launch_copilot_custom() {
    local base_flags custom_args
    base_flags=$(get_copilot_flags)
    echo ""
    echo "Enter your Copilot arguments (e.g. '--help', '--model <name>' or"
    echo "'-p \"summarise automations.yaml\"' for a one-off answer):"
    if [ -n "$base_flags" ]; then
        echo "Note: these will be added automatically: $base_flags"
    fi
    echo -n "> copilot "
    read -r custom_args

    if [ -z "$custom_args" ]; then
        echo "No arguments provided. Starting default session..."
        launch_copilot_new
    else
        echo "🚀 Running: copilot $base_flags $custom_args"
        sleep 1
        eval "\"\$(copilot_bin)\" $base_flags $custom_args"
    fi
}

# The browser flow can't work here: it waits for a callback on the
# container's localhost, which the browser can't reach. The device code is
# also posted as a Home Assistant notification (login-url-watcher.sh).
launch_copilot_login() {
    echo ""
    echo "🔐 GitHub Copilot login"
    echo "══════════════════════"
    echo ""
    if [ -n "${COPILOT_GITHUB_TOKEN:-}" ]; then
        echo "ℹ️  copilot_github_token is set in the add-on options, and it takes"
        echo "   precedence over a login made here."
        echo ""
    fi
    echo "Open https://github.com/login/device (also sent as a Home Assistant"
    echo "notification) and enter the code shown below."
    echo ""
    "$(copilot_bin)" login --device-code
    echo ""
    pause_for_menu
}

launch_update_copilot() {
    echo "🔄 Updating GitHub Copilot CLI..."
    if "$(copilot_bin)" update; then
        echo "✅ Done. New sessions use the new version."
    else
        echo "❌ Update failed. Keeping the current version."
    fi
    pause_for_menu
}
launch_github_auth() {
    echo ""
    echo "🐙 GitHub CLI Authentication"
    echo "════════════════════════════"
    echo ""

    # Check if gh is installed
    if ! command -v gh &>/dev/null; then
        echo "❌ GitHub CLI (gh) is not installed!"
        echo "   Update the add-on to get gh pre-installed."
        echo ""
        printf "Press Enter to return to menu..." >&2
        read -r
        return
    fi

    # Check current auth status
    echo "Checking current authentication status..."
    echo ""
    if gh auth status 2>/dev/null; then
        echo ""
        echo "✅ You are already authenticated!"
        echo ""
        echo "Options:"
        echo "  1) Keep current login"
        echo "  2) Login to a different account"
        echo ""
        printf "Choice [1-2] (default: 1): " >&2
        read -r auth_choice

        if [ "$auth_choice" != "2" ]; then
            echo ""
            printf "Press Enter to return to menu..." >&2
            read -r
            return
        fi
    fi

    echo ""
    echo "Choose authentication method:"
    echo ""
    echo "  1) 🌐 Browser login (if you have browser access)"
    echo "  2) 🔑 Token login (recommended for containers)"
    echo ""
    printf "Choice [1-2] (default: 2): " >&2
    read -r method_choice

    echo ""
    if [ "$method_choice" = "1" ]; then
        echo "Starting browser authentication..."
        gh auth login --web
    else
        echo "To create a personal access token:"
        echo ""
        echo "  1. Go to: https://github.com/settings/tokens"
        echo "  2. Click 'Generate new token (classic)'"
        echo "  3. Select scopes: repo, read:org, workflow"
        echo "  4. Generate and copy the token"
        echo ""
        gh auth login --with-token <<< "$(read -rsp 'Paste your token: ' token; echo "$token")" 2>/dev/null || {
            # Fallback to interactive if the above fails
            echo ""
            gh auth login -p https -h github.com
        }
    fi

    echo ""
    echo "Verifying authentication..."
    if gh auth status 2>/dev/null; then
        echo ""
        echo "✅ GitHub authentication successful!"
        echo "   Credentials saved to: $GH_CONFIG_DIR"
        echo "   They will persist across reboots."
    else
        echo ""
        echo "⚠️  Authentication may have failed. Try again or use 'gh auth login' from bash."
    fi

    echo ""
    printf "Press Enter to return to menu..." >&2
    read -r
}

launch_bash_shell() {
    echo "🐚 Dropping to bash shell..."
    echo "Tip: Run 'copilot' manually, type 'exit' to return to this menu"
    sleep 1
    bash
    # Returns here when user types 'exit', loop in main() shows menu again
}

exit_session_picker() {
    echo "👋 Goodbye!"
    exit 0
}

# Main execution flow
main() {
    while true; do
        compute_menu_numbers
        show_banner
        show_menu
        choice=$(get_user_choice)

        case "$choice" in
            1)
                launch_copilot_new
                ;;
            2)
                launch_copilot_continue
                ;;
            3)
                launch_copilot_resume
                ;;
            4)
                launch_copilot_custom
                ;;
            5)
                launch_copilot_login
                ;;
            6)
                launch_github_auth
                ;;
            7)
                launch_copilot_model
                ;;
            "$NUM_UPDATE")
                if is_update_available; then
                    launch_update_copilot
                fi
                ;;
            "$NUM_BASH")
                launch_bash_shell
                ;;
            "$NUM_EXIT")
                exit_session_picker
                ;;
            *)
                echo ""
                echo "❌ Invalid choice: '$choice'"
                echo "Please select a number between 1-${NUM_EXIT}"
                echo ""
                printf "Press Enter to continue..." >&2
                read -r
                ;;
        esac
    done
}

# Run main function, unless sourced by the tests
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi