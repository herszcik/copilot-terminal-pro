#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
    echo "FAIL (production run.sh): $*" >&2
    exit 1
}

bashio::log.info() { :; }
bashio::log.warning() { :; }
bashio::log.error() { :; }

config_tmux_mouse=false
config_apk_packages=''
config_pip_packages=''
config_permission_mode=''
config_copilot_model=''
config_working_directory=''
config_auto_launch=true
config_copilot_extra_args=''
config_copilot_token=''
config_copilot_auto_update=''
bashio::config() {
    case "$1" in
        permission_mode) printf '%s\n' "${config_permission_mode:-${2:-}}" ;;
        copilot_model) printf '%s\n' "$config_copilot_model" ;;
        working_directory) printf '%s\n' "$config_working_directory" ;;
        auto_launch) printf '%s\n' "$config_auto_launch" ;;
        copilot_extra_args) printf '%s\n' "$config_copilot_extra_args" ;;
        copilot_github_token) printf '%s\n' "$config_copilot_token" ;;
        copilot_auto_update) printf '%s\n' "${config_copilot_auto_update:-${2:-}}" ;;
        tmux_mouse) printf '%s\n' "$config_tmux_mouse" ;;
        persistent_apk_packages) printf '%s\n' "$config_apk_packages" ;;
        persistent_pip_packages) printf '%s\n' "$config_pip_packages" ;;
        *) printf '%s\n' "${2:-}" ;;
    esac
}
# Load only the production entrypoint. No helper script may redefine its functions.
CLAUDE_RUN_SH_SKIP_MAIN=true
source "$repo_root/claude-terminal/run.sh"

HOME="$tmp_dir/home"
TMUX_WRAPPER_PATH="$tmp_dir/tmux-claude"
mkdir -p "$HOME"
setup_tmux
grep -qx 'set -g mouse off' "$HOME/.tmux.conf" || fail "tmux mouse should default to off"

config_tmux_mouse=true
setup_tmux
grep -qx 'set -g mouse on' "$HOME/.tmux.conf" || fail "tmux mouse option should enable mouse mode"

config_tmux_mouse=''
setup_tmux
grep -qx 'set -g mouse off' "$HOME/.tmux.conf" || fail "empty optional bool should safely disable mouse mode"

# Copilot and other apps in the pane emit OSC 52. tmux defaults to set-clipboard=external, which
# drops what applications in the pane send, and only emits OSC 52 outwards when the
# outer terminal advertises the Ms capability.
grep -qx 'set -g set-clipboard on' "$HOME/.tmux.conf" || \
    fail "tmux must accept and forward OSC 52 from applications"
# ...but tmux must not answer a program's OSC 52 read with its paste buffer
grep -qx 'set -g get-clipboard off' "$HOME/.tmux.conf" || \
    fail "tmux must not answer OSC 52 clipboard reads"
if command -v tmux >/dev/null && tmux -L gc-check -f /dev/null start-server \; show -g get-clipboard >/dev/null 2>&1; then
    tmux -L gc-check -f "$HOME/.tmux.conf" new-session -d "sleep 5" 2>/dev/null || true
    [ "$(tmux -L gc-check show -gv get-clipboard 2>/dev/null)" = off ] || \
        fail "a real tmux should load get-clipboard off from the generated conf"
    tmux -L gc-check kill-server 2>/dev/null || true
fi
grep -qx "set -as terminal-features ',\*:clipboard'" "$HOME/.tmux.conf" || \
    fail "tmux must advertise the clipboard capability so OSC 52 reaches ttyd"
grep -qx "set -as terminal-features ',xterm\*:RGB'" "$HOME/.tmux.conf" || \
    fail "tmux must advertise 24-bit colour so Copilot uses its full theme"

# ~/.tmux.conf is rewritten on every start, so user settings live in
# ~/.tmux.local.conf. It must be sourced last, or the defaults would win.
[ "$(grep -v '^#' "$HOME/.tmux.conf" | grep -v '^$' | tail -1)" = 'source-file -q ~/.tmux.local.conf' ] || \
    fail "tmux.conf must source ~/.tmux.local.conf as its last setting"
grep -qx 'set -g focus-events on' "$HOME/.tmux.conf" || \
    fail "tmux must pass focus events through to Copilot"

# tmux keeps Copilot running when the tab closes, so ttyd must not ask
# "Reload site?" / "Leave site?" on every reload or close.
grep -q -- '--client-option disableLeaveAlert=true' "$repo_root/claude-terminal/run.sh" || \
    fail "ttyd must start with its leave alert turned off"

# The frontend fix has to be reachable from the page that embeds ttyd.
clipboard_bridge="$repo_root/claude-terminal/image-service/public/terminal-clipboard.js"
terminal_page="$repo_root/claude-terminal/image-service/public/index.html"
[ -f "$clipboard_bridge" ] || fail "clipboard bridge is missing"
grep -q 'src="terminal-clipboard.js"' "$terminal_page" || \
    fail "terminal page must load the clipboard bridge"
grep -q 'installTerminalClipboard(iframe)' "$terminal_page" || \
    fail "terminal page must attach the clipboard bridge to the ttyd iframe"

# The on-screen keyboard shrinks the visual viewport but not 100vh, so without
# this the prompt ends up behind the keyboard.
grep -q 'window.visualViewport' "$terminal_page" || \
    fail "terminal page must follow the visual viewport so the keyboard cannot cover the prompt"
grep -q 'interactive-widget=resizes-content' "$terminal_page" || \
    fail "the viewport must shrink with the on-screen keyboard, not sit behind it"

PERSIST_INSTALL_LOG="$tmp_dir/persist-install.log"
PERSIST_INSTALL_BIN="$tmp_dir/persist-install"
PERSIST_INSTALL_SOURCE="$tmp_dir/no-bundled-installer"
export PERSIST_INSTALL_LOG
cat > "$PERSIST_INSTALL_BIN" << 'CAPTURE_EOF'
#!/usr/bin/env bash
printf '%s\n' '---' "$@" >> "$PERSIST_INSTALL_LOG"
for argument in "$@"; do
    if [ -n "${PERSIST_INSTALL_FAIL_ON:-}" ] && [ "$argument" = "$PERSIST_INSTALL_FAIL_ON" ]; then
        exit 1
    fi
done
CAPTURE_EOF
chmod +x "$PERSIST_INSTALL_BIN"

config_apk_packages=$'tmux\nopenssh-client'
config_pip_packages=$'requests\nyaml'
setup_persistent_packages
printf '%s\n' '---' 'tmux' '---' 'openssh-client' '---' '--python' 'requests' 'yaml' > "$tmp_dir/expected.log"
cmp -s "$tmp_dir/expected.log" "$PERSIST_INSTALL_LOG" || fail "newline Bashio lists were not installed correctly"

config_apk_packages='["git","nano"]'
config_pip_packages='["httpx","ruff"]'
: > "$PERSIST_INSTALL_LOG"
setup_persistent_packages
printf '%s\n' '---' 'git' '---' 'nano' '---' '--python' 'httpx' 'ruff' > "$tmp_dir/expected.log"
cmp -s "$tmp_dir/expected.log" "$PERSIST_INSTALL_LOG" || fail "JSON Bashio lists were not installed correctly"

config_apk_packages='[]'
config_pip_packages=''
: > "$PERSIST_INSTALL_LOG"
setup_persistent_packages
[ ! -s "$PERSIST_INSTALL_LOG" ] || fail "empty package options should be a no-op"

# One optional package failure must not terminate add-on startup or skip the rest.
config_apk_packages=$'missing-package\ngit'
config_pip_packages=''
PERSIST_INSTALL_FAIL_ON='missing-package'
export PERSIST_INSTALL_FAIL_ON
: > "$PERSIST_INSTALL_LOG"
setup_persistent_packages
printf '%s\n' '---' 'missing-package' '---' 'git' > "$tmp_dir/expected.log"
cmp -s "$tmp_dir/expected.log" "$PERSIST_INSTALL_LOG" || fail "package failure did not continue safely"


# Launch flags: built once as shell text, then parsed exactly once by eval,
# so quoting in copilot_extra_args survives into separate argv entries.
argv_dump() { for a in "$@"; do printf '[%s]' "$a"; done; }
[ "$(build_copilot_flags)" = "--add-dir /data/uploads" ] || fail "no options should mean only the uploads folder"
config_permission_mode=manual
[ "$(build_copilot_flags)" = "--add-dir /data/uploads" ] || fail "manual approval needs no flag"
# --assisted-approval only works with -p: assisted is a setting instead
config_permission_mode=assisted
[ "$(build_copilot_flags)" = "--add-dir /data/uploads" ] || fail "assisted must not add a flag"
config_copilot_model=gpt-6.1-sol
[ "$(build_copilot_flags)" = "--add-dir /data/uploads --model gpt-6.1-sol" ] || fail "copilot_model must add --model"
# Not a model name: dropped, never passed to eval
config_copilot_model='x; touch pwned'
[ "$(build_copilot_flags)" = "--add-dir /data/uploads" ] || fail "an invalid copilot_model must be skipped"
config_copilot_model=''
config_permission_mode=allow-all
config_copilot_extra_args="--agent 'my agent'"
flags=$(build_copilot_flags)
got=$(eval "argv_dump $flags")
[ "$got" = "[--add-dir][/data/uploads][--allow-all][--agent][my agent]" ] || \
    fail "flags must parse into the expected argv, got: $got"
COPILOT_BIN="$tmp_dir/copilot"
SESSION_PICKER_BIN="$tmp_dir/copilot-session-picker"
launch=$(get_launch_command)
[[ "$launch" == *"Starting GitHub Copilot..."*"$COPILOT_BIN $flags" ]] || \
    fail "auto-launch command must start Copilot with the flags, got: $launch"
# Without the picker, picker mode falls back to launching Copilot directly
config_auto_launch=false
[[ "$(get_launch_command 2>/dev/null)" == *"$COPILOT_BIN $flags" ]] || \
    fail "picker-mode fallback must carry the flags too"
: > "$SESSION_PICKER_BIN"
[ "$(get_launch_command)" = "clear && $SESSION_PICKER_BIN" ] || fail "auto_launch false must show the picker"
config_auto_launch=true
[[ "$(get_launch_command)" == *"$COPILOT_BIN $flags; $SESSION_PICKER_BIN" ]] || \
    fail "the picker must follow Copilot when it exits"
config_permission_mode=''; config_copilot_extra_args=''
unset COPILOT_BIN SESSION_PICKER_BIN

# The Copilot token reaches the session through the environment
unset COPILOT_GITHUB_TOKEN
export_copilot_token
[ -z "${COPILOT_GITHUB_TOKEN:-}" ] || fail "no token configured, none exported"
config_copilot_token='github_pat_example'
export_copilot_token
[ "${COPILOT_GITHUB_TOKEN:-}" = github_pat_example ] || fail "copilot_github_token must be exported"
config_copilot_token=''; unset COPILOT_GITHUB_TOKEN

# Copilot instructions: installed and refreshed while the marker line is
# there (2.6.x's Claude Terminal Pro marker too), never replaced once the
# user has taken the file over
COPILOT_INSTRUCTIONS_SOURCE="$repo_root/claude-terminal/copilot/copilot-instructions.md"
instructions="$HOME/.copilot/copilot-instructions.md"
rm -rf "$HOME/.copilot"
setup_copilot_instructions
cmp -s "$COPILOT_INSTRUCTIONS_SOURCE" "$instructions" || fail "Copilot instructions not installed"
printf 'old managed copy\n' >> "$instructions"
setup_copilot_instructions
cmp -s "$COPILOT_INSTRUCTIONS_SOURCE" "$instructions" || fail "a managed copy must be refreshed"
printf '<!-- Managed by the Claude Terminal Pro add-on: old -->\n' > "$instructions"
setup_copilot_instructions
cmp -s "$COPILOT_INSTRUCTIONS_SOURCE" "$instructions" || fail "a copy from 2.6.x must be refreshed"
printf '# my own instructions\n' > "$instructions"
setup_copilot_instructions
[ "$(cat "$instructions")" = '# my own instructions' ] || fail "the user's own instructions must be kept"
unset COPILOT_INSTRUCTIONS_SOURCE

# Skills: each bundled skill is copied once, a changed one is kept
COPILOT_SKILLS_SOURCE="$repo_root/claude-terminal/copilot/skills"
skill="$HOME/.copilot/skills/persistent-package-manager/SKILL.md"
setup_copilot_skills
cmp -s "$COPILOT_SKILLS_SOURCE/persistent-package-manager/SKILL.md" "$skill" || fail "bundled skill not installed"
printf 'mine\n' > "$skill"
setup_copilot_skills
[ "$(cat "$skill")" = mine ] || fail "a skill the user changed must be kept"
unset COPILOT_SKILLS_SOURCE
# Approval mode: manual and assisted go into Copilot's defaultPermissionMode,
# only when the option changed, so a mode picked in /settings is kept
settings="$HOME/.copilot/settings.json"
rm -rf "$HOME/.copilot"; mkdir -p "$HOME/.copilot"
setup_permission_mode
[ ! -e "$settings" ] || fail "the default manual mode must leave settings.json alone"
printf '{"model":"auto"}\n' > "$settings"
config_permission_mode=assisted
setup_permission_mode
[ "$(jq -c . "$settings")" = '{"model":"auto","defaultPermissionMode":"assisted"}' ] || \
    fail "assisted must set defaultPermissionMode, got: $(cat "$settings")"
jq '.defaultPermissionMode = "manual"' "$settings" > "$settings.new" && mv "$settings.new" "$settings"
setup_permission_mode
[ "$(jq -r .defaultPermissionMode "$settings")" = manual ] || fail "an unchanged option must keep the user's /settings choice"
config_permission_mode=allow-all
setup_permission_mode
[ "$(jq -r .defaultPermissionMode "$settings")" = manual ] || fail "allow-all is a flag, not the setting"
config_permission_mode=''
setup_permission_mode
[ "$(jq -r .defaultPermissionMode "$settings")" = manual ] || fail "back to manual must write manual"
[ "$(cat "$HOME/.copilot/.addon-permission-mode")" = manual ] || fail "the option must be recorded"

# Diffs in the timeline: details unless the user picked a level with Ctrl+O
rm -f "$settings"
setup_copilot_display
[ "$(jq -r .timelineExpansion "$settings")" = details ] || fail "a new settings.json must get timelineExpansion details"
printf '{"timelineExpansion":"collapsed","model":"auto"}\n' > "$settings"
setup_copilot_display
[ "$(jq -c . "$settings")" = '{"timelineExpansion":"collapsed","model":"auto"}' ] || fail "a Ctrl+O choice must be kept"
printf '{ broken' > "$settings"
setup_copilot_display
[ "$(cat "$settings")" = '{ broken' ] || fail "invalid JSON must be left alone"

# Working directory: default, existing path, and a typo falls back
[ "$(get_working_directory)" = "/config" ] || fail "working_directory should default to /config"
config_working_directory="$tmp_dir"
[ "$(get_working_directory)" = "$tmp_dir" ] || fail "an existing working_directory should be used"
config_working_directory="$tmp_dir/does-not-exist"
[ "$(get_working_directory)" = "/config" ] || fail "a missing working_directory should fall back to /config"
config_working_directory=''

grep -q 'new-session -s copilot -c "${CLAUDE_WORKDIR:-/config}"' "$TMUX_WRAPPER_PATH" || \
    fail "tmux wrapper must start the copilot session in CLAUDE_WORKDIR"

# On the Alpine 3.24 base, bashio::config fails when the Supervisor API can't be
# reached. Under set -e an unguarded `x=$(bashio::config ...)` ends startup, so
# every option read must fall back to its default. The subshell runs in the
# background because bash ignores set -e in a subshell tested with || or if.
(
    set -e
    bashio::config() { return 1; }
    setup_tmux
    grep -qx 'set -g mouse off' "$HOME/.tmux.conf"
    [ "$(get_working_directory)" = "/config" ]
    [ "$(build_copilot_flags)" = "--add-dir /data/uploads" ]
    setup_permission_mode
    [[ "$(get_launch_command 2>/dev/null)" == *"/usr/local/bin/copilot --add-dir /data/uploads"* ]]
    unset COPILOT_GITHUB_TOKEN
    export_copilot_token
    [ -z "${COPILOT_GITHUB_TOKEN:-}" ]
    echo survived > "$tmp_dir/option-reads"
) &
wait $! || true
[ "$(cat "$tmp_dir/option-reads" 2>/dev/null)" = "survived" ] || \
    fail "a failed option read must fall back to the default, not end startup"
bad_reads=$(grep -nE '^\s*(local )?\w+=\$\(bashio::config [^)]*\)\s*$' "$repo_root/claude-terminal/run.sh" || true)
[ -z "$bad_reads" ] || fail "option reads without a fallback: $bad_reads"

# A venv from an older Python is rebuilt and its packages reinstalled
venv="$tmp_dir/venv"
mkdir -p "$venv/lib/python3.12/site-packages/"{Requests-2.32.3,pip-24.3.1,six-1.17.0,broken-1.0}.dist-info
printf 'version = 3.12.16\n' > "$venv/pyvenv.cfg"
printf 'Metadata-Version: 2.1\nName: Requests\nVersion: 2.32.3\n\nName: not-this\n' \
    > "$venv/lib/python3.12/site-packages/Requests-2.32.3.dist-info/METADATA"
printf 'Name: pip\n' > "$venv/lib/python3.12/site-packages/pip-24.3.1.dist-info/METADATA"
printf 'Name: six\n' > "$venv/lib/python3.12/site-packages/six-1.17.0.dist-info/METADATA"
printf 'Name: broken\n' > "$venv/lib/python3.12/site-packages/broken-1.0.dist-info/METADATA"
mkdir -p "$venv/lib/python3.12/site-packages/mytool-0.1.dist-info"
printf 'Name: mytool\n' > "$venv/lib/python3.12/site-packages/mytool-0.1.dist-info/METADATA"
printf '{"url": "git+https://example.com/mytool.git", "vcs_info": {"vcs": "git"}}\n' \
    > "$venv/lib/python3.12/site-packages/mytool-0.1.dist-info/direct_url.json"
fake_pip="$tmp_dir/fake-pip"
cat > "$fake_pip" << 'FAKE'
#!/usr/bin/env bash
# pip install -q ... NAME: the name is the last argument
name="${!#}"
[ "$name" = broken ] && exit 1
echo "$*" >> "$PIP_ARGS_LOG"
echo "$name" >> "$PIP_LOG"
FAKE
fake_python="$tmp_dir/fake-python"
cat > "$fake_python" << 'FAKE'
#!/usr/bin/env bash
# Every call must be isolated (-I), or Python imports from the current directory
[ "$1" = "-I" ] || exit 1
shift
[ "$1" = "-c" ] && { echo 3.14; exit 0; }
[ "$1 $2" = "-m venv" ] || exit 1
mkdir -p "$3/bin"
printf 'version = 3.14.10\n' > "$3/pyvenv.cfg"
cp "$FAKE_PIP" "$3/bin/pip"
FAKE
chmod +x "$fake_python" "$fake_pip"
export FAKE_PIP="$fake_pip" PIP_LOG="$tmp_dir/pip.log" PIP_ARGS_LOG="$tmp_dir/pip-args.log"
warnings="$tmp_dir/warnings"
bashio::log.warning() { echo "$*" >> "$warnings"; }
PERSIST_VENV="$venv" PYTHON_BIN="$fake_python" migrate_python_venv
[ "$(sort "$tmp_dir/pip.log" | tr '\n' ' ')" = "Requests six " ] || \
    fail "the rebuilt venv must reinstall the old packages (not pip), got: $(cat "$tmp_dir/pip.log")"
grep -q 'version = 3.14' "$venv/pyvenv.cfg" || fail "the venv must be recreated for the new Python"
[ ! -e "$venv/lib/python3.12" ] || fail "the old venv must be removed"
todo="$tmp_dir/reinstall-needed.txt"
grep -qx 'broken' "$todo" || fail "a failed reinstall must be kept in reinstall-needed.txt"
grep -qx 'mytool (from git+https://example.com/mytool.git)' "$todo" || \
    fail "a package installed from a URL must be listed with its source, not reinstalled by name"
! grep -q mytool "$tmp_dir/pip.log" || fail "a package installed from a URL must not be reinstalled from PyPI"
grep -q 'broken.*mytool\|mytool.*broken' "$warnings" || fail "packages to reinstall by hand must be named in the log"
grep -q -- '--timeout 10 --retries 1' "$tmp_dir/pip-args.log" || \
    fail "reinstalls must use a short timeout so an offline boot doesn't stall"
rm -f "$tmp_dir/pip.log"
PERSIST_VENV="$venv" PYTHON_BIN="$fake_python" migrate_python_venv
[ ! -e "$tmp_dir/pip.log" ] || fail "a venv for the current Python must be left alone"

# Files persist-install copied on an older Alpine release are named once.
# A file with an identical system copy was just reinstalled from the options.
persist="$tmp_dir/packages"
system="$tmp_dir/system"
mkdir -p "$persist/bin" "$persist/lib" "$system/usr/bin"
printf 'old htop\n' > "$persist/bin/htop"
printf 'old lib\n' > "$persist/lib/libfoo.so.1"
printf 'new ssh\n' > "$persist/bin/ssh"
printf 'new ssh\n' > "$system/usr/bin/ssh"
printf '3.24.1\n' > "$tmp_dir/alpine-release"
check_release() {
    PERSIST_ROOT="$persist" SYSTEM_ROOT="$system" ALPINE_RELEASE_FILE="$tmp_dir/alpine-release" \
        check_persisted_alpine_release
}
: > "$warnings"
check_release
grep -q 'from Alpine 3.21 to 3.24.*htop.*libfoo.so.1' "$warnings" || \
    fail "files from before the marker existed must be reported after the move to 3.24"
! grep -q 'ssh' "$warnings" || fail "a file just reinstalled from the options must not be reported"
[ "$(cat "$persist/.alpine-release")" = "3.24" ] || fail "the current release must be recorded"
: > "$warnings"
check_release
[ ! -s "$warnings" ] || fail "an unchanged release must not warn again"
printf '3.21.4\n' > "$tmp_dir/alpine-release"
rm -f "$persist/.alpine-release"
check_release
[ ! -s "$warnings" ] || fail "files from before the marker must not warn on a 3.21 image"
bashio::log.warning() { :; }

# Uploads older than 30 days go; newer ones and missing folders are fine
UPLOAD_PRUNE_DIRS="$tmp_dir/uploads $tmp_dir/images $tmp_dir/missing"
mkdir -p "$tmp_dir/uploads" "$tmp_dir/images"
touch "$tmp_dir/uploads/new.pdf"
touch -t 202001010000 "$tmp_dir/uploads/old.pdf" "$tmp_dir/images/pasted-1.png"
prune_uploads
[ -f "$tmp_dir/uploads/new.pdf" ] || fail "prune_uploads must keep recent uploads"
[ ! -e "$tmp_dir/uploads/old.pdf" ] || fail "prune_uploads must remove uploads older than 30 days"
[ ! -e "$tmp_dir/images/pasted-1.png" ] || fail "prune_uploads must also clear the pre-2.3.7 images folder"
unset UPLOAD_PRUNE_DIRS

# Copilot's backup day folders older than 30 days go, by the date in the name;
# anything else in the folder, and a symlinked folder, is left alone
COPILOT_BACKUP_DIR="$tmp_dir/copilot-backups"
old_day=$(date -d "@$(( $(date +%s) - 40 * 86400 ))" +%F)
new_day=$(date -d "@$(( $(date +%s) - 5 * 86400 ))" +%F)
mkdir -p "$COPILOT_BACKUP_DIR/$old_day" "$COPILOT_BACKUP_DIR/$new_day" "$COPILOT_BACKUP_DIR/keep-me" "$tmp_dir/elsewhere/2000-01-01"
touch "$COPILOT_BACKUP_DIR/$new_day/automations.yaml"
ln -s "$tmp_dir/elsewhere/2000-01-01" "$COPILOT_BACKUP_DIR/2000-01-01"
prune_copilot_backups
[ ! -e "$COPILOT_BACKUP_DIR/$old_day" ] || fail "a backup folder older than 30 days must be removed"
[ -f "$COPILOT_BACKUP_DIR/$new_day/automations.yaml" ] || fail "a recent backup folder must be kept"
[ -d "$COPILOT_BACKUP_DIR/keep-me" ] || fail "a folder not named after a date must be kept"
[ -d "$tmp_dir/elsewhere/2000-01-01" ] || fail "a symlinked day folder must not be followed"
rm -rf "$COPILOT_BACKUP_DIR"; mkdir -p "$tmp_dir/elsewhere/2000-02-02"
ln -s "$tmp_dir/elsewhere" "$COPILOT_BACKUP_DIR"
prune_copilot_backups
[ -d "$tmp_dir/elsewhere/2000-02-02" ] || fail "a symlinked backup folder must be left alone"
unset COPILOT_BACKUP_DIR


# Boot runs from /, not the image's WORKDIR /config (writable by other add-ons)
[ "$(sed -n '/^main() {/,/^}/p' "$repo_root/claude-terminal/run.sh" | grep -v '^ *#' | sed -n 2p | tr -d ' ')" = "cd/" ] || \
    fail "main() must start with cd /"
# persist-install's Python must not import from the current directory
! grep -v '^ *#' "$repo_root/claude-terminal/scripts/persist-install" | grep -E 'python3 +-m' | grep -q . || \
    fail "persist-install must run python3 -I"


echo "Production run.sh regression suite passed"
