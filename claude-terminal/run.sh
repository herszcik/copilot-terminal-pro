#!/usr/bin/with-contenv bashio
# shellcheck shell=bash

# Enable strict error handling
set -e
set -o pipefail

# Initialize the environment for Copilot CLI using /data (HA best practice)
init_environment() {
    # Use /data exclusively - guaranteed writable by HA Supervisor
    local data_home="/data/home"
    local config_dir="/data/.config"
    local cache_dir="/data/.cache"
    local state_dir="/data/.local/state"
    local gh_config_dir="/data/.config/gh"
    local persist_root="/data/packages"
    local persist_bin="$persist_root/bin"
    local persist_lib="$persist_root/lib"
    local persist_python="$persist_root/python"
    local auto_update

    bashio::log.info "Initializing the Copilot environment in /data..."

    # Create all required directories
    if ! mkdir -p "$data_home" "$config_dir/gh" "$cache_dir" "$state_dir" "/data/.local" \
                  "$persist_bin" "$persist_lib" "$persist_python"; then
        bashio::log.error "Failed to create directories in /data"
        exit 1
    fi

    # Set permissions
    chmod 755 "$data_home" "$config_dir" "$cache_dir" "$state_dir" "$gh_config_dir" \
              "$persist_root" "$persist_bin" "$persist_lib" "$persist_python"

    # Set XDG and application environment variables. Copilot keeps its login,
    # settings and sessions in $HOME/.copilot and the versions it downloads
    # in $XDG_CACHE_HOME/copilot.
    export HOME="$data_home"
    export XDG_CONFIG_HOME="$config_dir"
    export XDG_CACHE_HOME="$cache_dir"
    export XDG_STATE_HOME="$state_dir"
    export XDG_DATA_HOME="/data/.local/share"

    # copilot_auto_update: false keeps the version baked into the image
    auto_update=$(bashio::config 'copilot_auto_update' 'true') || auto_update='true'
    if [ "$auto_update" = "false" ]; then
        export COPILOT_AUTO_UPDATE=false
    else
        unset COPILOT_AUTO_UPDATE
    fi

    # GitHub CLI persistent configuration
    export GH_CONFIG_DIR="$gh_config_dir"

    # Setup persistent package paths (HIGHEST PRIORITY)
    export PATH="$persist_bin:$persist_python/venv/bin:$data_home/.local/bin:$PATH"
    export LD_LIBRARY_PATH="$persist_lib:${LD_LIBRARY_PATH:-}"
    export PKG_CONFIG_PATH="$persist_lib/pkgconfig:${PKG_CONFIG_PATH:-}"

    # Python virtual environment if it exists
    if [ -d "$persist_python/venv" ]; then
        export VIRTUAL_ENV="$persist_python/venv"
        bashio::log.info "  - Python venv: active"
    fi

    # Create profile script for persistent environment variables
    # This ensures ALL bash sessions (including ttyd shells) have correct PATH
    cat > /etc/profile.d/persistent-packages.sh << 'PROFILE_EOF'
# Persistent package environment - auto-loaded for all bash sessions
export HOME="/data/home"
export XDG_CONFIG_HOME="/data/.config"
export XDG_CACHE_HOME="/data/.cache"
export XDG_STATE_HOME="/data/.local/state"
export XDG_DATA_HOME="/data/.local/share"

# GitHub CLI persistent configuration
export GH_CONFIG_DIR="/data/.config/gh"

# Persistent package paths (HIGHEST PRIORITY)
export PATH="/data/packages/bin:/data/packages/python/venv/bin:/data/home/.local/bin:$PATH"
export LD_LIBRARY_PATH="/data/packages/lib:${LD_LIBRARY_PATH:-}"
export PKG_CONFIG_PATH="/data/packages/lib/pkgconfig:${PKG_CONFIG_PATH:-}"

# Python virtual environment if it exists
if [ -d "/data/packages/python/venv" ]; then
    export VIRTUAL_ENV="/data/packages/python/venv"
fi
PROFILE_EOF
    if [ "$auto_update" = "false" ]; then
        printf '\n# copilot_auto_update: false\nexport COPILOT_AUTO_UPDATE=false\n' >> /etc/profile.d/persistent-packages.sh
    fi

    chmod 644 /etc/profile.d/persistent-packages.sh
    bashio::log.info "  - Profile script created: /etc/profile.d/persistent-packages.sh"

    bashio::log.info "Environment initialized:"
    bashio::log.info "  - Home: $HOME"
    bashio::log.info "  - Config: $XDG_CONFIG_HOME"
    bashio::log.info "  - Copilot config: $HOME/.copilot"
    bashio::log.info "  - GitHub config: $GH_CONFIG_DIR"
    bashio::log.info "  - Cache: $XDG_CACHE_HOME"
    bashio::log.info "  - Persistent packages: $persist_root"
    bashio::log.info "  - Copilot auto-update: $auto_update"
}

# Older versions let npm and pip caches pile up in /data, inflating HA backups
# (HOME is /data/home, so npm's ~/.npm persisted). The Dockerfile now points
# both caches at /tmp or disables them; this removes what is left behind.
clean_persistent_storage() {
    rm -rf "$HOME/.npm" "$XDG_CACHE_HOME/pip"
    prune_uploads
    prune_copilot_backups
}

# Copilot's instructions tell it to copy a file in /config to
# /config/.copilot-backups/<YYYY-MM-DD>/ before changing it. They are in /config,
# so in every HA backup: drop day folders older than BACKUP_MAX_AGE_DAYS, by
# the date in the name (cp -p keeps the files' old times). A symlinked folder
# is left alone: other add-ons can write to /config.
prune_copilot_backups() {
    local root="${COPILOT_BACKUP_DIR:-/config/.copilot-backups}"
    local days="${BACKUP_MAX_AGE_DAYS:-30}"
    local cutoff dir name pruned=0
    [ -d "$root" ] && [ ! -L "$root" ] || return 0
    cutoff=$(date -d "@$(( $(date +%s) - days * 86400 ))" +%F 2>/dev/null) || return 0
    for dir in "$root"/*; do
        name="${dir##*/}"
        [[ "$name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
        [ -d "$dir" ] && [ ! -L "$dir" ] || continue
        if [[ "$name" < "$cutoff" ]]; then
            rm -rf "$dir" && pruned=$((pruned + 1))
        fi
    done
    if [ "$pruned" -gt 0 ]; then
        bashio::log.info "Removed $pruned Copilot backup folder(s) older than $days days"
    fi
    return 0
}

# Files pasted, dropped or uploaded in the panel are only needed while Copilot
# works on them, so drop ones older than UPLOAD_MAX_AGE_DAYS. /data/images is
# where images went before 2.3.7. Both are left out of backups.
prune_uploads() {
    local days="${UPLOAD_MAX_AGE_DAYS:-30}"
    local dir pruned=0 count
    for dir in ${UPLOAD_PRUNE_DIRS:-/data/uploads /data/images}; do
        [ -d "$dir" ] || continue
        count=$(find "$dir" -type f -mtime +"$days" -print -delete 2>/dev/null | wc -l)
        pruned=$((pruned + count))
    done
    if [ "$pruned" -gt 0 ]; then
        bashio::log.info "Removed $pruned uploaded file(s) older than $days days"
    fi
    return 0
}

# The persist-install venv in /data belongs to the Python that created it.
# When an update brings a new Python (Alpine 3.21's 3.12 -> 3.24's 3.14), its
# packages stop importing and its own pip breaks, and nothing repairs it:
# venv/bin/python still resolves, to the new interpreter. Recreate the venv
# and reinstall what it held from PyPI, one package at a time (needs the
# network). A package installed from a URL, a path or a wheel (PEP 610
# direct_url.json) is not reinstalled by name, which could fetch an unrelated
# PyPI package. What needs a manual reinstall is kept in a file, because the
# old venv, and with it the list, is gone after this boot.
migrate_python_venv() {
    local venv="${PERSIST_VENV:-/data/packages/python/venv}"
    local python="${PYTHON_BIN:-python3}"
    local todo="${venv%/*}/reinstall-needed.txt"
    [ -f "$venv/pyvenv.cfg" ] || return 0

    local old new
    old=$(sed -n -E 's/^version(_info)? *= *([0-9]+\.[0-9]+).*/\2/p' "$venv/pyvenv.cfg")
    new=$("$python" -I -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) || return 0
    if [ -z "$old" ] || [ -z "$new" ] || [ "$old" = "$new" ]; then
        return 0
    fi

    local -a packages=() manual=()
    local info name url
    for info in "$venv/lib/python$old/site-packages"/*.dist-info; do
        [ -f "$info/METADATA" ] || continue
        name=$(sed -n '/^Name:/{s/^Name: *//;p;q;}' "$info/METADATA")
        case "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" in
            ''|pip|setuptools|wheel) continue ;;
        esac
        if [ -f "$info/direct_url.json" ]; then
            url=$(jq -r '.url // empty' "$info/direct_url.json" 2>/dev/null) || url=""
            manual+=("$name${url:+ (from $url)}")
        else
            packages+=("$name")
        fi
    done

    bashio::log.warning "Python changed from $old to $new: rebuilding the persist-install venv"
    rm -rf "$venv"
    if ! "$python" -I -m venv "$venv"; then
        bashio::log.error "Could not recreate $venv; persist-install --python will create it again"
        return 0
    fi

    # Short timeout and one retry: this runs before the terminal starts, so
    # an offline boot must not wait out pip's defaults for every package
    for name in "${packages[@]}"; do
        bashio::log.info "  Reinstalling: $name"
        "$venv/bin/pip" install -q --disable-pip-version-check --timeout 10 --retries 1 "$name" || \
            manual+=("$name")
    done
    if [ "${#manual[@]}" -gt 0 ]; then
        printf '%s\n' "${manual[@]}" > "$todo"
        bashio::log.warning "Reinstall these with persist-install --python (list kept in $todo): ${manual[*]}"
    else
        rm -f "$todo"
    fi
}

# Binaries and libraries that persist-install copied into /data/packages come
# from the Alpine release they were installed on, and /data/packages/lib is
# first on LD_LIBRARY_PATH. After the base image moves to a new release, name
# the files to reinstall. Runs after the auto-install: packages listed in the
# add-on options were just installed into the system and copied again, so an
# identical system file means the copy is current. The container's system
# files come from the image, so a manual install from before has none.
check_persisted_alpine_release() {
    local root="${PERSIST_ROOT:-/data/packages}"
    local system="${SYSTEM_ROOT:-}"
    local marker="$root/.alpine-release"
    local current previous
    current=$(cut -d. -f1,2 "${ALPINE_RELEASE_FILE:-/etc/alpine-release}" 2>/dev/null) || return 0
    [ -n "$current" ] || return 0
    # No marker: the files predate 2.3.8, and the base was 3.21 from early 2025
    previous=$(cat "$marker" 2>/dev/null || echo "3.21")

    if [ "$previous" != "$current" ]; then
        local -a stale=()
        local file name
        for file in "$root"/bin/* "$root"/lib/*; do
            [ -f "$file" ] || continue
            name=${file##*/}
            if cmp -s "$file" "$system/usr/bin/$name" || cmp -s "$file" "$system/usr/sbin/$name" || \
                cmp -s "$file" "$system/usr/lib/$name"; then
                continue
            fi
            stale+=("$name")
        done
        if [ "${#stale[@]}" -gt 0 ]; then
            bashio::log.warning "The base image moved from Alpine $previous to $current. These files were installed with persist-install on $previous and may not work: ${stale[*]}"
            bashio::log.warning "Reinstall the packages they came from with persist-install"
        fi
    fi
    mkdir -p "$root" && printf '%s\n' "$current" > "$marker"
}

# Setup tmux configuration and session wrapper
setup_tmux() {
    local tmux_conf="${HOME}/.tmux.conf"
    local tmux_mouse
    local tmux_wrapper="${TMUX_WRAPPER_PATH:-/usr/local/bin/tmux-claude}"

    tmux_mouse=$(bashio::config 'tmux_mouse' 'false') || tmux_mouse='false'
    case "${tmux_mouse:-false}" in
        true|on|yes|1) tmux_mouse="on" ;;
        *) tmux_mouse="off" ;;
    esac
    bashio::log.info "Setting up tmux..."

    cat > "$tmux_conf" << TMUX_EOF
# Rewritten on every add-on start, so edits here don't survive a restart.
# Put your own settings in ~/.tmux.local.conf: it is sourced at the end, so
# it overrides anything below, and the add-on never touches it.

# Mouse mode is disabled by default so ttyd/browser copy and paste keeps working.
set -g mouse ${tmux_mouse}

# Let applications in the pane (e.g. Copilot or vim) set the clipboard through
# OSC 52 and forward it out to ttyd. The default 'external' drops what they send.
set -g set-clipboard on

# ...but never let them read it. With get-clipboard at its default, 'buffer',
# tmux itself answers an OSC 52 read with its top paste buffer: whatever was
# last copied in tmux. Adapted from owine/claude-terminal-home-assistant#533.
set -g get-clipboard off

# tmux only emits OSC 52 when the outer terminal advertises the 'Ms' capability.
# ttyd's frontend always accepts it, so declare it instead of trusting terminfo.
set -as terminal-features ',*:clipboard'

# ttyd's xterm.js draws 24-bit colour, but its TERM (xterm-256color) doesn't
# say so. Without RGB tmux would squash colours to 256, and Copilot falls back
# to its 16-colour palette: no prompt highlight or code backgrounds.
set -as terminal-features ',xterm*:RGB'

# Large scrollback buffer
set -g history-limit 50000

# Reduce escape-time so copilot/vim feel responsive inside tmux
set -g escape-time 20

# Pass focus in/out events through, so Copilot and vim notice the
# terminal regaining focus
set -g focus-events on

# Start window and pane numbering at 1 (easier to reach on keyboard)
set -g base-index 1
setw -g pane-base-index 1
set -g renumber-windows on

# Status bar
set -g status-bg colour235
set -g status-fg colour136
set -g status-left '[#S] '
set -g status-right '%H:%M'

# Your overrides, last so they win. -q: a missing file is not an error.
source-file -q ~/.tmux.local.conf
TMUX_EOF

    # Wrapper: attach to existing 'copilot' session, or create a fresh one that runs the launch command
    cat > "$tmux_wrapper" << 'WRAPPER_EOF'
#!/bin/bash
if tmux has-session -t copilot 2>/dev/null; then
    exec tmux attach-session -t copilot
else
    exec tmux new-session -s copilot -c "${CLAUDE_WORKDIR:-/config}" bash -c 'eval "$CLAUDE_LAUNCH_CMD"'
fi
WRAPPER_EOF
    chmod +x "$tmux_wrapper"

    bashio::log.info "tmux configured (${tmux_conf})"
}

# Install the bundled Home Assistant plugin into Copilot CLI
# (ESJavadex/claude-homeassistant-plugins, copied into the image at build time).
# It is a Claude Code plugin; Copilot CLI installs those and runs their skills
# and hooks. It teaches Copilot current Home Assistant syntax and checks every
# YAML edit.
#   - first start: register the local marketplace and install the plugin
#   - home_assistant_plugin: false: disable it; true again: enable it
# Copilot loads a plugin from a local marketplace live, never copied, so an
# add-on update with a newer plugin needs nothing here. Acts only when the
# option changed (state file), so a plugin disabled or removed with /plugin
# stays that way; never blocks startup and needs no network.
setup_ha_plugin() {
    local marketplace_dir="${HA_PLUGIN_MARKETPLACE_DIR:-/opt/claude-plugins/claude-homeassistant-plugins}"
    local marketplace="claude-homeassistant-plugins"
    local plugin_id="homeassistant-config@${marketplace}"
    local state_file="$HOME/.copilot/.addon-ha-plugin"
    local enabled previous installed

    enabled=$(bashio::config 'home_assistant_plugin' 'true') || enabled='true'
    [ "$enabled" = "false" ] || enabled='true'

    if [ ! -f "$marketplace_dir/homeassistant-config/.claude-plugin/plugin.json" ]; then
        bashio::log.info "Home Assistant plugin: not bundled in this image"
        return 0
    fi
    if ! command -v copilot >/dev/null 2>&1; then
        bashio::log.warning "Home Assistant plugin: copilot not found, skipping"
        return 0
    fi

    previous=$(cat "$state_file" 2>/dev/null) || previous=''
    if [ "$previous" = "$enabled" ]; then
        bashio::log.info "Home Assistant plugin: home_assistant_plugin=${enabled}, nothing to do"
        return 0
    fi

    # Every call is capped so a hung CLI can never block startup.
    local -a limit=()
    if command -v timeout >/dev/null 2>&1; then
        limit=(timeout 60)
    fi
    ha_plugin_cli() { ${limit[@]+"${limit[@]}"} copilot plugin "$@" </dev/null >/dev/null 2>&1; }

    # "true" or "false" (its enabled flag) when installed, empty when not
    installed=$(${limit[@]+"${limit[@]}"} copilot plugin list --json </dev/null 2>/dev/null \
        | jq -r --arg m "$marketplace" \
            '.[]? | select(.name == "homeassistant-config" and .marketplace == $m) | .enabled' 2>/dev/null) || installed=''

    if [ "$enabled" = "true" ]; then
        if [ -z "$installed" ]; then
            # Fails harmlessly when the marketplace is already registered
            ha_plugin_cli marketplace add "$marketplace_dir" || true
            if ha_plugin_cli install "$plugin_id"; then
                bashio::log.info "Home Assistant plugin: installed (turn off with the home_assistant_plugin option or /plugin)"
            else
                bashio::log.warning "Home Assistant plugin: install failed, will retry on next start"
                return 0
            fi
        elif [ "$installed" = "false" ]; then
            ha_plugin_cli enable "$plugin_id" && bashio::log.info "Home Assistant plugin: enabled"
        fi
    elif [ "$installed" = "true" ]; then
        ha_plugin_cli disable "$plugin_id" || true
        bashio::log.info "Home Assistant plugin: disabled by the home_assistant_plugin option"
    fi

    mkdir -p "$(dirname "$state_file")"
    printf '%s\n' "$enabled" > "$state_file"
}

# Install the session picker as copilot-session-picker
setup_session_picker() {
    local source="/opt/scripts/copilot-session-picker.sh"
    local target="${SESSION_PICKER_BIN:-/usr/local/bin/copilot-session-picker}"
    if [ -f "$source" ]; then
        if ! cp "$source" "$target"; then
            bashio::log.error "Failed to copy the session picker script"
            exit 1
        fi
        chmod +x "$target"
        bashio::log.info "Session picker script installed successfully"
    else
        bashio::log.warning "Session picker script not found, using auto-launch mode only"
    fi
}
# Home Assistant status line (scripts/ha-statusline.sh). The add-on's
# statusline option is a list of pieces in display order: a piece name
# (ha-statusline --segments), --- for a new line, or an entity as sensor.x or
# Label=sensor.x. -sensor.car_* leaves entities out of the home pieces (a
# battery or a device that is often off). Empty means the default layout,
# off turns it off.
# The script is always installed, so a status line of your own can include
# the home with `ha-statusline --home`. ~/.copilot/settings.json only gets
# our statusLine when it has none or already has ours: one set up by hand is
# never replaced, and off only removes ours.
setup_statusline() {
    local script_source="${HA_STATUSLINE_SOURCE:-/opt/scripts/ha-statusline.sh}"
    local script_bin="${HA_STATUSLINE_BIN:-/usr/local/bin/ha-statusline}"
    local config_file="${HA_STATUSLINE_CONFIG:-/data/.config/ha-statusline.json}"
    local settings_file="${COPILOT_SETTINGS_FILE:-$HOME/.copilot/settings.json}"
    local items item label entity_id segments enabled=true
    local layout='[]' exclude='[]'

    if [ -f "$script_source" ]; then
        if ! { cp "$script_source" "$script_bin" && chmod 755 "$script_bin"; }; then
            bashio::log.warning "Could not install the Home Assistant status line"
            return 0
        fi
    fi
    segments=" $("$script_bin" --segments 2>/dev/null | tr '\n' ' ') "

    items=$(normalize_config_list "$(bashio::config 'statusline' '')")
    while IFS= read -r item; do
        item="${item#"${item%%[![:space:]]*}"}"
        item="${item%"${item##*[![:space:]]}"}"
        [ -n "$item" ] || continue
        if [ "$item" = 'off' ]; then
            enabled=false
        elif [ "$item" = '---' ] || [[ "$segments" == *" $item "* ]]; then
            layout=$(jq -c --arg s "$item" '. + [{s: $s}]' <<< "$layout")
        elif [[ "$item" == -* ]]; then
            item="${item//[[:space:]]/}"
            if [[ ! "$item" =~ ^-[a-z0-9_*]+\.[a-z0-9_*]+$ ]]; then
                bashio::log.warning "  Status line: skipping '$item' (to leave entities out, write -sensor.car_battery or -sensor.car_*)"
                continue
            fi
            exclude=$(jq -c --arg p "${item#-}" '. + [$p]' <<< "$exclude")
        else
            if [[ "$item" == *=* ]]; then
                label="${item%%=*}"
                entity_id="${item#*=}"
            else
                label=''
                entity_id="$item"
            fi
            entity_id="${entity_id//[[:space:]]/}"
            if [[ ! "$entity_id" =~ ^[a-z0-9_]+\.[a-z0-9_]+$ ]]; then
                bashio::log.warning "  Status line: skipping '$item' (not a piece name or an entity ID like sensor.living_room_co2)"
                continue
            fi
            layout=$(jq -c --arg id "$entity_id" --arg label "$label" \
                '. + [{s: "entity", id: $id, label: ($label | gsub("^\\s+|\\s+$"; "") | .[0:16])}]' <<< "$layout")
        fi
    done <<< "$items"

    # No pieces (only exclusions, or only invalid items) means the default layout
    if ! { mkdir -p "$(dirname "$config_file")" \
        && jq -n --argjson l "$layout" --argjson x "$exclude" \
            '{layout: (if ($l | length) > 0 then $l else null end), exclude: $x}' > "$config_file"; }; then
        bashio::log.warning "Status line: could not write $config_file"
    fi

    apply_statusline_setting "$settings_file" "$script_bin" "$enabled"
    return 0
}

# apply_statusline_setting <settings.json> <script> <true|false>
# Sets statusLine to our script when the file has none or already has ours,
# and removes ours when turned off. Anything else is the user's and is kept.
apply_statusline_setting() {
    local settings_file="$1" script_bin="$2" enabled="$3" current tmp

    mkdir -p "$(dirname "$settings_file")"
    if [ ! -s "$settings_file" ]; then
        [ "$enabled" = true ] || return 0
        printf '{}\n' > "$settings_file"
    fi
    if ! current=$(jq -r '.statusLine.command // empty' "$settings_file" 2>/dev/null); then
        bashio::log.warning "Status line: $settings_file is not valid JSON, leaving it alone"
        return 0
    fi

    tmp=$(mktemp "$settings_file.XXXXXX")
    if [ "$enabled" != true ]; then
        if [ "$current" = "$script_bin" ]; then
            jq 'del(.statusLine)' "$settings_file" > "$tmp" && mv -f "$tmp" "$settings_file"
            bashio::log.info "Home Assistant status line turned off"
        fi
    elif [ -z "$current" ] || [ "$current" = "$script_bin" ]; then
        # footer.showCustom: Copilot draws a custom status line only with it
        # on. footer.showQuota: the plan's credits used this month, as VS Code
        # shows them ("Plan: 8,560/20,000 (42% used)"); off by default in
        # Copilot. A false the user set is kept for either.
        jq --arg cmd "$script_bin" \
            '.statusLine = {type: "command", command: $cmd, padding: 0, refreshInterval: 30}
             | if .footer.showCustom == null then .footer.showCustom = true else . end
             | if .footer.showQuota == null then .footer.showQuota = true else . end' \
            "$settings_file" > "$tmp" && mv -f "$tmp" "$settings_file"
        bashio::log.info "Home Assistant status line enabled"
    else
        # Not the command itself: it may carry a token in its arguments
        bashio::log.info "Status line: keeping your own. Add the home to it with: ha-statusline --home"
    fi
    rm -f "$tmp"
    return 0
}

# Show each edit's diff (red and green lines) in the timeline, as Claude Code
# did, instead of only "Edited 1 file +2 -1". Ctrl+O cycles collapsed, groups
# and details and saves the choice, so only a missing setting is filled in.
setup_copilot_display() {
    local settings_file="${COPILOT_SETTINGS_FILE:-$HOME/.copilot/settings.json}"
    local tmp

    mkdir -p "$(dirname "$settings_file")"
    [ -s "$settings_file" ] || printf '{}\n' > "$settings_file"
    tmp=$(mktemp "$settings_file.XXXXXX")
    if ! jq 'if .timelineExpansion == null then .timelineExpansion = "details" else . end' \
        "$settings_file" > "$tmp" 2>/dev/null; then
        rm -f "$tmp"
        bashio::log.warning "Copilot display: $settings_file is not valid JSON, leaving it alone"
        return 0
    fi
    mv -f "$tmp" "$settings_file"
}

# permission_mode manual and assisted set Copilot's defaultPermissionMode:
# --assisted-approval only works with -p. allow-all is the --allow-all flag
# (build_copilot_flags), which also covers resumed sessions. The setting is
# only written when the option changed (state file), so a mode chosen in
# /settings is kept until then.
setup_permission_mode() {
    local settings_file="${COPILOT_SETTINGS_FILE:-$HOME/.copilot/settings.json}"
    local state_file="$HOME/.copilot/.addon-permission-mode"
    local mode previous tmp

    mode=$(bashio::config 'permission_mode' 'manual') || mode='manual'
    case "$mode" in
        assisted|allow-all) ;;
        *) mode=manual ;;
    esac
    previous=$(cat "$state_file" 2>/dev/null) || previous=''
    [ "$mode" != "${previous:-manual}" ] || return 0

    mkdir -p "$(dirname "$settings_file")" "$(dirname "$state_file")"
    if [ "$mode" != allow-all ]; then
        [ -s "$settings_file" ] || printf '{}\n' > "$settings_file"
        tmp=$(mktemp "$settings_file.XXXXXX")
        if ! jq --arg m "$mode" '.defaultPermissionMode = $m' "$settings_file" > "$tmp" 2>/dev/null; then
            rm -f "$tmp"
            bashio::log.warning "Approval mode: $settings_file is not valid JSON, leaving it alone"
            return 0
        fi
        mv -f "$tmp" "$settings_file"
        bashio::log.info "Approval mode: new sessions start in ${mode} (/permissions changes it)"
    fi
    printf '%s\n' "$mode" > "$state_file"
}

# Setup persistent package manager
setup_persistent_packages() {
    local persist_install="${PERSIST_INSTALL_BIN:-/usr/local/bin/persist-install}"
    local persist_install_source="${PERSIST_INSTALL_SOURCE:-/opt/scripts/persist-install}"

    # Install persist-install command globally
    if [ -f "$persist_install_source" ]; then
        cp "$persist_install_source" "$persist_install"
        chmod +x "$persist_install"
        bashio::log.info "Persistent package manager installed: 'persist-install'"
    fi

    # Auto-install packages from configuration
    auto_install_packages
}

# Run the user's init_commands once per start, after persistent packages and
# before the terminal (#33). They come from the add-on options, which only HA
# admins can change; nothing is read from /config, where other add-ons can
# write. Each command gets INIT_COMMAND_TIMEOUT seconds so a mistake can't
# keep the panel down: long-running services must put themselves in the
# background (nohup ... &).
run_init_commands() {
    local commands command status output_file
    local timeout_seconds="${INIT_COMMAND_TIMEOUT:-120}"

    commands=$(normalize_config_list "$(bashio::config 'init_commands' '')")
    [ -n "$commands" ] || return 0

    bashio::log.info "Running init_commands from configuration..."
    while IFS= read -r command; do
        [ -n "$command" ] || continue
        bashio::log.info "  Running: $command"
        # Output goes to a file, not a pipe: a service started in the
        # background keeps stdout open, and a pipe would wait for it
        output_file=$(mktemp)
        if (cd /config && timeout "$timeout_seconds" bash -c "$command") < /dev/null > "$output_file" 2>&1; then
            status=0
        else
            status=$?
        fi
        while IFS= read -r line; do
            bashio::log.info "  [init] $line"
        done < "$output_file"
        rm -f "$output_file"
        # 124 from coreutils timeout, 143 (SIGTERM) from BusyBox's
        if [ "$status" -eq 124 ] || [ "$status" -eq 143 ]; then
            bashio::log.warning "  Stopped after ${timeout_seconds}s (use 'nohup ... &' for services): $command"
        elif [ "$status" -ne 0 ]; then
            bashio::log.warning "  Exited with status $status: $command"
        fi
    done <<< "$commands"
}

# Normalize both Bashio list formats seen across Supervisor generations:
# newline-separated values and JSON arrays.
normalize_config_list() {
    local raw="$1"

    # bashio prints "null" for an option missing from the stored config
    if [ -z "$raw" ] || [ "$raw" = "[]" ] || [ "$raw" = "null" ]; then
        return 0
    fi

    if printf '%s' "$raw" | jq -e 'type == "array"' >/dev/null 2>&1; then
        printf '%s' "$raw" | jq -r '.[]'
    else
        printf '%s\n' "$raw"
    fi
}

# Auto-install packages from add-on configuration
auto_install_packages() {
    local apk_packages
    local pip_packages
    local package
    local persist_install="${PERSIST_INSTALL_BIN:-/usr/local/bin/persist-install}"
    local -a pip_package_list=()

    apk_packages=$(normalize_config_list "$(bashio::config 'persistent_apk_packages' '')")
    pip_packages=$(normalize_config_list "$(bashio::config 'persistent_pip_packages' '')")

    if [ -n "$apk_packages" ]; then
        bashio::log.info "Auto-installing system packages from config..."
        while IFS= read -r package; do
            if [ -n "$package" ]; then
                bashio::log.info "  Installing: $package"
                "$persist_install" "$package" || bashio::log.warning "Failed to install: $package"
            fi
        done <<< "$apk_packages"
    fi

    if [ -n "$pip_packages" ]; then
        bashio::log.info "Auto-installing Python packages from config..."
        while IFS= read -r package; do
            [ -n "$package" ] && pip_package_list+=("$package")
        done <<< "$pip_packages"

        if [ "${#pip_package_list[@]}" -gt 0 ]; then
            bashio::log.info "  Installing: ${pip_package_list[*]}"
            "$persist_install" --python "${pip_package_list[@]}" || \
                bashio::log.warning "Failed to install Python packages"
        fi
    fi
}

# Legacy monitoring functions removed - using simplified /data approach

# Flags added to every Copilot launch, as shell text. The launch command (and
# the session picker) evals it exactly once, so ordinary quoting in
# copilot_extra_args works: --agent 'my agent' arrives as one argument.
build_copilot_flags() {
    # Files pasted or dropped in the panel land in /data/uploads, outside the
    # working directory, so Copilot would ask before every read. Give it
    # access up front.
    local flags="--add-dir /data/uploads"
    local extra model

    # permission_mode allow-all. --allow-all-tools alone still asks before a
    # path outside the working directory or a URL; --allow-all covers tools,
    # paths and URLs. manual and assisted are a setting (setup_permission_mode).
    if [ "$(bashio::config 'permission_mode' 'manual')" = "allow-all" ]; then
        flags="$flags --allow-all"
    fi

    # A name Copilot doesn't offer still starts the session, but every
    # prompt then fails, so at least refuse what can't be a model name.
    model=$(bashio::config 'copilot_model' '') || model=''
    if [ -n "$model" ] && [ "$model" != "null" ]; then
        if [[ "$model" =~ ^[A-Za-z0-9][A-Za-z0-9._:/-]*$ ]]; then
            flags="$flags --model $model"
        else
            bashio::log.warning "copilot_model '$model' is not a model name (see /model in Copilot); using Copilot's default"
        fi
    fi

    extra=$(bashio::config 'copilot_extra_args' '') || extra=''
    if [ -n "$extra" ] && [ "$extra" != "null" ]; then
        flags="$flags $extra"
    fi

    echo "$flags"
}

# Directory the tmux session starts in. Defaults to /config; a path that
# doesn't exist logs a warning and falls back, so a typo can't leave a dead
# terminal. Copilot asks its folder-trust question per new directory.
get_working_directory() {
    local dir
    dir=$(bashio::config 'working_directory' '') || dir=''
    if [ -z "$dir" ] || [ "$dir" = "null" ]; then
        echo "/config"
    elif [ -d "$dir" ]; then
        echo "$dir"
    else
        bashio::log.warning "working_directory '$dir' does not exist; starting in /config instead"
        echo "/config"
    fi
}

# A token from the options reaches every copilot in the session through the
# environment (tmux inherits it from this script). COPILOT_GITHUB_TOKEN takes
# precedence over a /login account and, unlike GH_TOKEN, leaves the gh CLI's
# own login alone. The value itself is never logged.
export_copilot_token() {
    local token
    token=$(bashio::config 'copilot_github_token' '') || token=''
    if [ -n "$token" ] && [ "$token" != "null" ]; then
        export COPILOT_GITHUB_TOKEN="$token"
        bashio::log.info "COPILOT_GITHUB_TOKEN set from add-on configuration"
        if [[ "$token" == ghp_* ]]; then
            bashio::log.warning "copilot_github_token is a classic token (ghp_), which Copilot does not accept; use a fine-grained token with the Copilot Requests permission"
        fi
    fi
}

# Personal instructions for Copilot (~/.copilot/copilot-instructions.md):
# persist-install, /config and the HA APIs. Refreshed on every start while
# the file still starts with the add-on's marker line; once the user removes
# that line (or replaces the file), it is theirs and never touched again.
# The marker of 2.6.x ("Claude Terminal Pro add-on") still counts as ours.
setup_copilot_instructions() {
    local source="${COPILOT_INSTRUCTIONS_SOURCE:-/opt/copilot/copilot-instructions.md}"
    local target="$HOME/.copilot/copilot-instructions.md"
    local marker='<!-- Managed by the (Copilot|Claude) Terminal Pro add-on'

    [ -f "$source" ] || return 0
    if [ -L "$target" ] || { [ -e "$target" ] && ! head -n 1 "$target" | grep -qE "$marker"; }; then
        bashio::log.info "Copilot instructions: keeping your own $target"
        return 0
    fi
    if mkdir -p "$(dirname "$target")" && cp "$source" "$target"; then
        bashio::log.info "Copilot instructions installed: $target"
    else
        bashio::log.warning "Copilot instructions: could not write $target"
    fi
}

# Personal skills for Copilot (~/.copilot/skills), e.g. how to install
# packages that survive a restart. A skill is copied only when it is missing,
# so the user's changes to it are kept.
setup_copilot_skills() {
    local source_dir="${COPILOT_SKILLS_SOURCE:-/opt/copilot/skills}"
    local target_dir="$HOME/.copilot/skills"
    local skill name

    [ -d "$source_dir" ] || return 0
    mkdir -p "$target_dir"
    for skill in "$source_dir"/*/; do
        [ -f "${skill}SKILL.md" ] || continue
        name=$(basename "$skill")
        [ -e "$target_dir/$name" ] && continue
        if cp -r "$skill" "$target_dir/$name"; then
            bashio::log.info "  - Copilot skill installed: $name"
        fi
    done
    return 0
}

# Determine the launch command based on configuration
# Session picker handles its own loop, so Copilot exiting returns to the menu (#6)
get_launch_command() {
    local auto_launch start_cmd
    local picker="${SESSION_PICKER_BIN:-/usr/local/bin/copilot-session-picker}"

    auto_launch=$(bashio::config 'auto_launch' 'true') || auto_launch='true'
    start_cmd="clear && echo 'Welcome to Copilot Terminal Pro!' && echo '' && echo 'Starting GitHub Copilot...' && sleep 1 && ${COPILOT_BIN:-/usr/local/bin/copilot} $(build_copilot_flags)"

    if [ "$auto_launch" = "true" ]; then
        # Auto-launch Copilot first, then fall back to session picker on exit
        if [ -f "$picker" ]; then
            echo "${start_cmd}; ${picker}"
        else
            echo "${start_cmd}"
        fi
    else
        # Show interactive session picker (has its own while-true loop)
        if [ -f "$picker" ]; then
            echo "clear && ${picker}"
        else
            bashio::log.warning "Session picker not found, falling back to auto-launch"
            echo "${start_cmd}"
        fi
    fi
}

# True if the user has mapped this container port to a host port.
# DEV_DIRECT_ACCESS=1 (docker/podman -e, for local testing without a
# Supervisor) forces it; add-on users have no way to set it.
port_is_published() {
    [ "${DEV_DIRECT_ACCESS:-0}" = "1" ] && return 0
    local host_port
    host_port=$(bashio::app.port "${1}" 2>/dev/null || true)
    [ -n "${host_port}" ] && [ "${host_port}" != "null" ]
}

# Start image upload service
start_image_service() {
    local image_port=7680
    local ttyd_port=7681
    local upload_dir="/data/uploads"
    local service_dir="/opt/image-service"
    local server_file="${service_dir}/server.mjs"

    bashio::log.info "Starting image upload service on port ${image_port}..."

    # Create upload directory if it doesn't exist
    mkdir -p "${upload_dir}"
    chmod 755 "${upload_dir}"

    # Export environment variables for the image service
    export IMAGE_SERVICE_PORT="${image_port}"
    export TTYD_PORT="${ttyd_port}"
    export UPLOAD_DIR="${upload_dir}"
    VOICE_STT_PROVIDER=$(bashio::config 'voice_stt_provider' '') || VOICE_STT_PROVIDER=''
    VOICE_LANGUAGE=$(bashio::config 'voice_language' '') || VOICE_LANGUAGE=''
    [ "$VOICE_STT_PROVIDER" != 'null' ] || VOICE_STT_PROVIDER=''
    [ "$VOICE_LANGUAGE" != 'null' ] || VOICE_LANGUAGE=''
    export VOICE_STT_PROVIDER VOICE_LANGUAGE
    ADDON_VERSION="$(bashio::app.version)" || ADDON_VERSION=""
    export ADDON_VERSION

    # Without a published port, only ingress (and the container itself) may
    # connect; other add-ons on the hassio network are refused.
    if port_is_published "${image_port}"; then
        export ALLOW_DIRECT_ACCESS=1
        bashio::log.warning "Port ${image_port} is published: the web UI is reachable without a Home Assistant login"
    else
        export ALLOW_DIRECT_ACCESS=0
    fi

    # Check if server.mjs exists
    if [ ! -f "${server_file}" ]; then
        bashio::log.error "server.mjs not found at ${server_file}"
        ls -la "${service_dir}"
        return 1
    fi

    # Check if node_modules exists
    if [ ! -d "${service_dir}/node_modules" ]; then
        bashio::log.error "node_modules not found in ${service_dir}"
        bashio::log.info "Attempting to install dependencies..."
        cd "${service_dir}" && npm install || bashio::log.error "npm install failed"
        cd - > /dev/null
    fi

    # Start with better error logging (run from current directory with absolute path)
    bashio::log.info "Starting Node.js service from ${server_file}..."
    node "${server_file}" 2>&1 | while IFS= read -r line; do
        bashio::log.info "[Image Service] $line"
    done &

    # Store the PID for potential cleanup
    local image_service_pid=$!
    bashio::log.info "Image service started (PID: ${image_service_pid})"

    # Give it a moment to start
    sleep 3

    # Check if it's running
    if kill -0 "${image_service_pid}" 2>/dev/null; then
        bashio::log.info "Image service is running successfully"
    else
        bashio::log.error "Image service failed to start! Check logs above for errors"
        return 1
    fi
}

# Post Copilot's device login code as an HA notification when it appears,
# and dismiss it after login (see scripts/login-url-watcher.sh)
start_login_url_watcher() {
    local watcher="/opt/scripts/login-url-watcher.sh"
    if [ ! -f "$watcher" ]; then
        bashio::log.warning "Login URL watcher not found: $watcher"
        return 0
    fi
    # With a token from the options there is no login to help with
    if [ -n "${COPILOT_GITHUB_TOKEN:-}" ]; then
        bashio::log.info "Login watcher not needed (copilot_github_token is set)"
        return 0
    fi
    bashio::log.info "Starting login watcher in background"
    bash "$watcher" 2>&1 | while IFS= read -r line; do
        bashio::log.info "[Login watcher] $line"
    done &
}

# Start main web terminal
start_web_terminal() {
    local port=7681
    bashio::log.info "Starting web terminal on port ${port}..."
    bashio::log.info "HOME=${HOME}"

    # Shared with the session picker, which launches Copilot itself
    export_copilot_token
    export COPILOT_FLAGS
    COPILOT_FLAGS=$(build_copilot_flags)
    if [[ "$COPILOT_FLAGS" == *"--allow-all"* ]]; then
        bashio::log.warning "Copilot will run with --allow-all (no permission prompts for tools, paths or URLs)"
    fi
    export CLAUDE_WORKDIR
    CLAUDE_WORKDIR=$(get_working_directory)
    bashio::log.info "Working directory: ${CLAUDE_WORKDIR}"

    # Get the appropriate launch command based on configuration
    local launch_command
    launch_command=$(get_launch_command)

    # Log the configuration being used
    local auto_launch
    auto_launch=$(bashio::config 'auto_launch' 'true') || auto_launch='true'
    bashio::log.info "Auto-launch Copilot: ${auto_launch}"

    # Start the image upload service first
    start_image_service

    # Export launch command so the tmux wrapper and session can access it
    export CLAUDE_LAUNCH_CMD="$launch_command"

    # Pre-create the persistent tmux session so the first browser connection is instant
    if ! tmux has-session -t copilot 2>/dev/null; then
        bashio::log.info "Creating persistent tmux session 'copilot'..."
        tmux new-session -d -s copilot -c "$CLAUDE_WORKDIR" bash -c 'eval "$CLAUDE_LAUNCH_CMD"'
    else
        bashio::log.info "Reusing existing tmux session 'copilot'..."
    fi

    start_login_url_watcher

    # ttyd has no login of its own. Unless 7681 is published for direct access,
    # bind it to loopback so only the image service proxy can reach it, not
    # other add-ons on the internal hassio network.
    local interface=127.0.0.1
    if port_is_published 7681; then
        interface=0.0.0.0
        bashio::log.warning "Port 7681 is published: ttyd is reachable without a Home Assistant login"
    fi

    # ttyd attaches every browser connection to the persistent tmux session.
    # If Copilot is running and you close the browser tab, it keeps running.
    # Reopening the tab re-attaches to the same session.
    # So ttyd's own "leave site?" prompt on reload or close is not needed: it
    # warns that closing ends the command, which tmux prevents.
    exec ttyd \
        --port "${port}" \
        --interface "${interface}" \
        --writable \
        --ping-interval 30 \
        --client-option disableLeaveAlert=true \
        "${TMUX_WRAPPER_PATH:-/usr/local/bin/tmux-claude}"
}
# Run health check
run_health_check() {
    if [ -f "/opt/scripts/health-check.sh" ]; then
        bashio::log.info "Running system health check..."
        chmod +x /opt/scripts/health-check.sh
        /opt/scripts/health-check.sh || bashio::log.warning "Some health checks failed but continuing..."
    fi
}

# Main execution
main() {
    # The image's WORKDIR is /config, which other add-ons and Samba users can
    # write to. Python puts the current directory first on its import path,
    # so a planted venv.py there would run as root at boot. Steps that want
    # /config name it. Adapted from owine/claude-terminal-home-assistant#531.
    cd /

    bashio::log.info "Initializing Copilot Terminal Pro add-on..."

    # Run diagnostics first (especially helpful for VirtualBox issues)
    run_health_check

    init_environment
    clean_persistent_storage
    migrate_python_venv
    setup_tmux
    setup_ha_plugin
    setup_session_picker
    setup_statusline
    setup_permission_mode
    setup_copilot_display
    setup_copilot_instructions
    setup_copilot_skills
    setup_persistent_packages
    check_persisted_alpine_release
    run_init_commands
    start_web_terminal
}

# Execute main function
if [ "${CLAUDE_RUN_SH_SKIP_MAIN:-false}" != "true" ]; then
    main "$@"
fi
