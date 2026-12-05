#!/usr/bin/env bash
# Session picker layout: the box banner and full labels on a wide terminal,
# a short form that fits a phone (about 45 columns) on a narrow one; and the
# Copilot launches it makes.
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
    echo "FAIL (session picker): $*" >&2
    exit 1
}

# shellcheck source=/dev/null
source "$repo_root/claude-terminal/scripts/copilot-session-picker.sh"

# No terminal to reset or clear, and no copilot to ask for its version
reset_terminal() { :; }
clear() { :; }
get_installed_version() { echo 1.0.121; }

# Display width: emoji count two cells, the emoji selector none
width() {
    python3 -c '
import sys
for line in sys.stdin.read().splitlines():
    w = 0
    for ch in line:
        o = ord(ch)
        if o == 0xFE0F: continue
        w += 2 if (o >= 0x1F000 or o in (0x23E9, 0x274C)) else 1
    print(w)'
}

render() {  # render <cols>
    COLS="$1"
    stty() { [ "$1" = size ] && echo "24 $COLS"; }
    compute_menu_numbers
    { show_banner; show_menu; } 2>/dev/null
}

for auto_update in true false; do
    export COPILOT_AUTO_UPDATE=$auto_update
    compute_menu_numbers

    narrow=$(render 45)
    max=$(printf '%s\n' "$narrow" | width | sort -n | tail -1)
    [ "$max" -le 45 ] || fail "a line is $max cells wide at 45 columns (auto_update=$auto_update)"
    ! grep -q '╔' <<<"$narrow" || fail "no box banner on a narrow terminal"
    grep -q 'Session Picker' <<<"$narrow" || fail "narrow header missing"
    grep -q '^Copilot CLI: 1.0.121$' <<<"$narrow" || fail "narrow version line"
    grep -q '^  1) .*New session (default)$' <<<"$narrow" || fail "narrow menu missing option 1"
    grep -q '^  5) .*Copilot login' <<<"$narrow" || fail "narrow menu missing the login"
    grep -q '^  7) .*Choose model' <<<"$narrow" || fail "narrow menu missing the model choice"
    grep -q "^  ${NUM_EXIT}) .*Exit" <<<"$narrow" || fail "narrow menu missing Exit"
    if [ "$auto_update" = true ]; then
        grep -q '^  8) .*Update Copilot CLI$' <<<"$narrow" || fail "narrow update option"
        [ "$NUM_EXIT" = 10 ] || fail "with updates on, Exit is 10"
    else
        ! grep -q 'Update' <<<"$narrow" || fail "no update option with copilot_auto_update off"
        [ "$NUM_BASH" = 8 ] && [ "$NUM_EXIT" = 9 ] || fail "without updates, bash and Exit move up"
    fi

    wide=$(render 80)
    grep -q '╔' <<<"$wide" || fail "box banner on a wide terminal"
    grep -q 'Continue most recent session (--continue)' <<<"$wide" || fail "full labels on a wide terminal"
    max=$(printf '%s\n' "$wide" | width | sort -n | tail -1)
    [ "$max" -le 64 ] || fail "wide layout is $max cells, more than 64"
done
! grep -qi claude <<<"$wide$narrow" || fail "the menu must not mention Claude"

# Copilot launches: flags first, then the mode, since --resume takes an
# optional value and would swallow a following option
COPILOT_BIN="$tmp_dir/copilot"
printf '#!/bin/sh\nfor a in "$@"; do printf "[%%s]" "$a"; done > "%s/copilot-argv"\n' "$tmp_dir" > "$COPILOT_BIN"
chmod +x "$COPILOT_BIN"
sleep() { :; }
export COPILOT_GITHUB_TOKEN=x
COPILOT_FLAGS="--add-dir /data/uploads --allow-all --agent 'my agent'"
launch_copilot_resume >/dev/null 2>&1
[ "$(cat "$tmp_dir/copilot-argv")" = "[--add-dir][/data/uploads][--allow-all][--agent][my agent][--resume]" ] || \
    fail "resume argv, got: $(cat "$tmp_dir/copilot-argv")"
launch_copilot_continue >/dev/null 2>&1
[ "$(cat "$tmp_dir/copilot-argv")" = "[--add-dir][/data/uploads][--allow-all][--agent][my agent][--continue]" ] || \
    fail "continue argv, got: $(cat "$tmp_dir/copilot-argv")"
launch_copilot_new >/dev/null 2>&1
[ "$(cat "$tmp_dir/copilot-argv")" = "[--add-dir][/data/uploads][--allow-all][--agent][my agent]" ] || \
    fail "new session argv, got: $(cat "$tmp_dir/copilot-argv")"
# The model choice opens Copilot with /model as its first prompt
launch_copilot_model >/dev/null 2>&1
[ "$(cat "$tmp_dir/copilot-argv")" = "[--add-dir][/data/uploads][--allow-all][--agent][my agent][-i][/model]" ] || \
    fail "model argv, got: $(cat "$tmp_dir/copilot-argv")"
launch_copilot_custom >/dev/null 2>&1 <<< "-p 'two words'"
[ "$(cat "$tmp_dir/copilot-argv")" = "[--add-dir][/data/uploads][--allow-all][--agent][my agent][-p][two words]" ] || \
    fail "custom argv, got: $(cat "$tmp_dir/copilot-argv")"
# The login always uses the device code: the browser flow can't reach the
# container's localhost
launch_copilot_login >/dev/null 2>&1 <<< ""
[ "$(cat "$tmp_dir/copilot-argv")" = "[login][--device-code]" ] || \
    fail "login argv, got: $(cat "$tmp_dir/copilot-argv")"
rm -f "$tmp_dir/copilot-argv"
COPILOT_BIN="$tmp_dir/missing-copilot"
out=$(launch_copilot_new 2>&1 </dev/null) || fail "a missing Copilot should return to the menu, not fail"
grep -q 'not installed' <<<"$out" || fail "a missing Copilot should say so"
[ ! -e "$tmp_dir/copilot-argv" ] || fail "nothing should run without a Copilot binary"
unset COPILOT_BIN COPILOT_FLAGS COPILOT_GITHUB_TOKEN

# Option 4 uses 🔧: ⚙️ is one cell in some terminals and two in others
! grep -v '^ *#' "$repo_root/claude-terminal/scripts/copilot-session-picker.sh" | grep -q '⚙' || \
    fail "the menu should not use ⚙️, whose width varies between terminals"
grep -c '4) 🔧 ' "$repo_root/claude-terminal/scripts/copilot-session-picker.sh" | grep -qx 2 || \
    fail "option 4 should show 🔧 and one space in both menus"

echo "Session picker layout tests passed"