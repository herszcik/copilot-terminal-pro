#!/usr/bin/env bash
# setup_ha_plugin: installs the bundled Home Assistant plugin into Copilot CLI
# once, follows the home_assistant_plugin option, and never overrides the
# user's own choice made with /plugin. Uses a fake `copilot` that records
# calls and keeps plugin state.
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
    echo "FAIL (ha plugin): $*" >&2
    exit 1
}

bashio::log.info() { :; }
bashio::log.warning() { :; }
bashio::log.error() { :; }

config_ha_plugin=true
bashio::config() {
    case "$1" in
        home_assistant_plugin) printf '%s\n' "$config_ha_plugin" ;;
        *) printf '%s\n' "${2:-}" ;;
    esac
}

export CLAUDE_RUN_SH_SKIP_MAIN=true
# shellcheck source=/dev/null
source "$repo_root/claude-terminal/run.sh"

export HOME="$tmp_dir/home"
mkdir -p "$HOME"

# Bundled marketplace
export HA_PLUGIN_MARKETPLACE_DIR="$tmp_dir/mkt"
mkdir -p "$HA_PLUGIN_MARKETPLACE_DIR/homeassistant-config/.claude-plugin"
printf '{"name":"homeassistant-config","version":"2.1.4"}\n' \
    > "$HA_PLUGIN_MARKETPLACE_DIR/homeassistant-config/.claude-plugin/plugin.json"

# Fake copilot: state in $FAKE (installed + enabled flag), calls in $CALLS.
# Its `plugin list --json` has the shape Copilot CLI 1.0 prints.
export FAKE="$tmp_dir/fake" CALLS="$tmp_dir/calls"
mkdir -p "$tmp_dir/bin" "$FAKE"
cat > "$tmp_dir/bin/copilot" <<'SH'
#!/usr/bin/env bash
[ "$1" = plugin ] || exit 1
shift
echo "$*" >> "$CALLS"
id=homeassistant-config@claude-homeassistant-plugins
case "$*" in
    "list --json")
        if [ -f "$FAKE/enabled" ]; then
            printf '[{"name":"homeassistant-config","enabled":%s,"source":"live","marketplace":"claude-homeassistant-plugins","version":"2.1.4"},{"name":"browser-use","enabled":false,"source":"builtin","marketplace":"","version":"0.2.1"}]\n' \
                "$(cat "$FAKE/enabled")"
        else
            echo '[{"name":"browser-use","enabled":false,"source":"builtin","marketplace":"","version":"0.2.1"}]'
        fi ;;
    "marketplace add "*)
        [ -f "$FAKE/marketplace" ] && exit 1
        touch "$FAKE/marketplace" ;;
    "install $id") [ -f "$FAKE/marketplace" ] || exit 1; echo true > "$FAKE/enabled" ;;
    "disable $id") echo false > "$FAKE/enabled" ;;
    "enable $id") echo true > "$FAKE/enabled" ;;
    *) exit 1 ;;
esac
SH
chmod +x "$tmp_dir/bin/copilot"
export PATH="$tmp_dir/bin:$PATH"

calls() { cat "$CALLS" 2>/dev/null || true; }
reset_calls() { : > "$CALLS"; }

# 1. First start installs it
setup_ha_plugin
calls | grep -qx 'marketplace add .*' || fail "first start must register the marketplace"
calls | grep -qx 'install homeassistant-config@claude-homeassistant-plugins' || fail "first start must install"
[ "$(cat "$FAKE/enabled")" = true ] || fail "plugin should be enabled after install"

# 2. Second start does nothing
reset_calls
setup_ha_plugin
[ -z "$(calls)" ] || fail "unchanged start must not call copilot: $(calls)"

# 3. The user disables it with /plugin: later starts keep it disabled
echo false > "$FAKE/enabled"
reset_calls
setup_ha_plugin
[ -z "$(calls)" ] || fail "must not touch a plugin the user disabled: $(calls)"
[ "$(cat "$FAKE/enabled")" = false ] || fail "user's disable must survive a restart"

# 4. Option off disables it
echo true > "$FAKE/enabled"
config_ha_plugin=false
reset_calls
setup_ha_plugin
calls | grep -qx 'disable homeassistant-config@claude-homeassistant-plugins' || fail "option off must disable"
[ "$(cat "$FAKE/enabled")" = false ] || fail "plugin should be disabled"

# 5. Option back on enables it again
config_ha_plugin=true
reset_calls
setup_ha_plugin
calls | grep -qx 'enable homeassistant-config@claude-homeassistant-plugins' || fail "option back on must enable"
calls | grep -q '^install ' && fail "an installed plugin must be enabled, not reinstalled"
[ "$(cat "$FAKE/enabled")" = true ] || fail "plugin should be enabled again"

# 6. Option off on a fresh install never installs it
rm -rf "${FAKE:?}"/* "$HOME/.copilot"
config_ha_plugin=false
reset_calls
setup_ha_plugin
calls | grep -q '^install ' && fail "option off must not install"

# 7. A marketplace registered earlier (a failed add) still installs
config_ha_plugin=true
rm -rf "$HOME/.copilot"
touch "$FAKE/marketplace"
reset_calls
setup_ha_plugin
[ "$(cat "$FAKE/enabled" 2>/dev/null)" = true ] || fail "an already registered marketplace must not stop the install"

# 8. A failed install is retried on the next start
rm -rf "${FAKE:?}"/* "$HOME/.copilot"
chmod -x "$tmp_dir/bin/copilot"; printf '#!/bin/sh\n[ "$2" = install ] && exit 1\nexec "%s" "$@"\n' "$tmp_dir/bin/copilot.real" > "$tmp_dir/bin/copilot.wrap"
mv "$tmp_dir/bin/copilot" "$tmp_dir/bin/copilot.real"; chmod +x "$tmp_dir/bin/copilot.real"
mv "$tmp_dir/bin/copilot.wrap" "$tmp_dir/bin/copilot"; chmod +x "$tmp_dir/bin/copilot"
setup_ha_plugin
[ ! -f "$HOME/.copilot/.addon-ha-plugin" ] || fail "a failed install must not be recorded as done"
mv -f "$tmp_dir/bin/copilot.real" "$tmp_dir/bin/copilot"
setup_ha_plugin
[ "$(cat "$FAKE/enabled" 2>/dev/null)" = true ] || fail "the next start must retry the install"

# 9. Not bundled or no copilot: silent no-op
rm -rf "$HOME/.copilot"
HA_PLUGIN_MARKETPLACE_DIR="$tmp_dir/missing" setup_ha_plugin || fail "missing bundle must not fail"
PATH="/usr/bin:/bin" setup_ha_plugin || fail "missing copilot must not fail"

echo "ha plugin setup: all checks passed"