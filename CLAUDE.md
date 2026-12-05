# CLAUDE.md

This file provides guidance to coding agents (Claude Code, GitHub Copilot and others) when working with code in this repository.

## Project Overview

This repository contains Home Assistant add-ons, specifically the **Copilot Terminal Pro** add-on (version 3.0.0 and later), which provides a web-based terminal interface with GitHub Copilot CLI pre-installed and persistent package management. The add-on allows Home Assistant users to use GitHub Copilot directly from their dashboard. It is unofficial and not affiliated with GitHub.

**Fork Attribution:** This is a fork of [ESJavadex/claude-code-ha](https://github.com/ESJavadex/claude-code-ha) (Claude Terminal Pro, maintained by Javier Santos, [@esjavadex](https://github.com/esjavadex)) that runs GitHub Copilot CLI instead of Claude Code; that project is itself an enhanced fork of [heytcass/home-assistant-addons](https://github.com/heytcass/home-assistant-addons) by Tom Cassady. The repository is [herszcik/copilot-terminal-pro](https://github.com/herszcik/copilot-terminal-pro) (renamed from `claude-code-ha-plus-copilot`). Up to 2.6.3 the add-on was "Claude + Copilot Terminal", with Claude Code and Copilot side by side; that version is kept on the `claude-plus-copilot` branch.

The slug is `copilot_terminal_pro` (name "Copilot Terminal Pro", panel "Copilot Terminal", icon `mdi:robot-outline`), so Home Assistant treats 3.0.0 as a new add-on with its own `/data`, and it can run next to Claude Terminal Pro. The login notification ID also includes the container hostname. The add-on's folder in this repository is still `claude-terminal/`.

## Development Environment

### Setup
```bash
# Enter the development shell (NixOS/Nix)
nix develop

# Or with direnv (if installed)
direnv allow
```

### Core Development Commands
- `build-addon` - Build the add-on with Podman
- `run-addon` - Run add-on locally on port 7681 with volume mapping
- `lint-dockerfile` - Lint Dockerfile using hadolint
- `test-endpoint` - Test web endpoint availability (curl localhost:7681)

### Manual Commands (without aliases)
```bash
# Build
podman build -t local/copilot-terminal-pro ./claude-terminal

# Run locally
podman run -p 7680:7680 -p 7681:7681 -e DEV_DIRECT_ACCESS=1 -v $(pwd)/config:/config local/copilot-terminal-pro

# Lint
hadolint ./claude-terminal/Dockerfile

# Test endpoint
curl -X GET http://localhost:7681/
```

### Tests
- `tests/run-tests.sh` runs the shell and Node.js suites (session picker, login watcher, status line, HA plugin, persistent packages, `run.sh` in production mode, uploads, sidebar, voice, clipboard and key bar)
- `tests/browser/` holds the Playwright browser tests

## Architecture

### Add-on Structure (claude-terminal/)
- **config.yaml** - Home Assistant add-on configuration (multi-arch, ingress, ports, options, `backup_exclude`)
- **translations/en.yaml** - The label and help text for each option in the Configuration tab, and the Network tab's port warnings. Every new option needs an entry (`scripts/check-addon-metadata.py` checks)
- **Dockerfile** - Multi-architecture Alpine base, OCI labels, Node.js, GitHub Copilot CLI (the native musl binary from npm, with `npm install -g @github/copilot` as fallback; the build fails if neither works), the `ha` CLI, and the Home Assistant plugin marketplace cloned into `/opt/claude-plugins` from the `HA_PLUGINS_REF` tag (currently the herszcik fork, `v2.1.4-copilot.1`, which carries the `apply_patch` fix sent upstream as ESJavadex/claude-homeassistant-plugins#12); Supervisor supplies BUILD_VERSION from config.yaml
- **copilot/copilot-instructions.md** - Personal instructions for Copilot, copied to `~/.copilot/` on start while its first line is the add-on's marker (`setup_copilot_instructions`)
- **copilot/skills/** - Personal Copilot skills (`persistent-package-manager`), copied to `~/.copilot/skills` when missing (`setup_copilot_skills`)
- **run.sh** - Main startup script: sets up `/data`, tmux, the HA plugin, session picker, status line, Copilot instructions and skills, packages and init commands, then starts the image service and ttyd
- **scripts/** - Session picker (`copilot-session-picker.sh`), login watcher (`login-url-watcher.sh`: posts Copilot's device login link and code as an HA notification), `persist-install`, health check, HA CLI installer, API examples and `ha-statusline.sh` (Copilot CLI's status line: pieces in the `statusline` option order; HA states every 30 s and Supervisor backups/disk/repairs every 5 min are summarised by a background refresh into `/tmp/ha-statusline`, so a redraw never calls the API; the Supervisor token is only sent to `http(s)://supervisor`)
- **image-service/** - Node.js web page on port 7680 (the ingress panel) that embeds ttyd and handles file upload/paste, the Files sidebar, the Changes tab and voice input

### Key Components
1. **Web Terminal**: ttyd on port 7681, attached to a persistent tmux session named `copilot`, embedded in the image-service page on 7680
2. **Persistent State**: All Copilot state (login, settings, sessions) and installed packages live in the add-on's private `/data`
3. **Service Integration**: Home Assistant ingress support with panel icon
4. **Multi-Architecture**: Supports amd64 and aarch64 (armv7 was dropped in 2.3.9)

### Persistent State (`/data`)
`/data` is private to each installed add-on and survives restarts and updates. `run.sh` (`init_environment`) points everything there:
- `HOME=/data/home` - Copilot's `~/.copilot`: `config.json` (login and trusted folders), `settings.json` (user settings, including our `statusLine`), sessions, `copilot-instructions.md`, `skills/`, and logs in `~/.copilot/logs` (left out of backups)
- `/data/.cache/copilot` - Copilot's self-downloaded versions (`XDG_CACHE_HOME=/data/.cache`, left out of backups); XDG config/state dirs are also under `/data`
- `/data/.config/gh` - the `gh` CLI's login (`GH_CONFIG_DIR`)
- `/data/packages` - `persist-install` packages
- `/data/uploads` - files pasted, dropped or uploaded in the panel, pruned after 30 days
- `/data/options.json` - add-on options, written by the Supervisor on each start (bashio reads them from the Supervisor API, not this file)

Because `/data` is per add-on, installing the add-on from a different repository (or branch, or under another slug) starts with a fresh `/data`: the user must log in again and only options can be copied across (Configuration → Edit in YAML).

### Options (config.yaml)
`auto_launch`, `tmux_mouse`, `working_directory`, `copilot_github_token` (exported as `COPILOT_GITHUB_TOKEN`), `permission_mode` (`manual`/`assisted` set Copilot's `defaultPermissionMode` in `~/.copilot/settings.json` when the option changed, `setup_permission_mode`; `allow-all` → `--allow-all`), `copilot_model` (`--model`, checked against `^[A-Za-z0-9][A-Za-z0-9._:/-]*$`), `copilot_extra_args`, `copilot_auto_update` (false exports `COPILOT_AUTO_UPDATE=false`), `persistent_apk_packages`, `persistent_pip_packages`, `init_commands`, `voice_stt_provider`, `voice_language`, `statusline`, `home_assistant_plugin`.

### Container Execution Flow (`main` in run.sh)
1. Run the health check (Node, `/data`, whether the Copilot CLI runs, and network access to github.com, ghcr.io and api.githubcopilot.com)
2. Initialize `/data` directories and environment variables (`init_environment`), and write `/etc/profile.d/persistent-packages.sh` so every shell gets them
3. Remove leftover npm/pip caches and uploads older than 30 days (`clean_persistent_storage`); rebuild the persist-install venv after a Python upgrade (`migrate_python_venv`)
4. Configure tmux (`~/.tmux.conf` rewritten each start, with `xterm*:RGB` so Copilot gets 24-bit colour, `~/.tmux.local.conf` for user overrides) and the `tmux-claude` wrapper that attaches to the `copilot` session
5. Install, enable or disable the bundled Home Assistant plugin in Copilot (`setup_ha_plugin`, option `home_assistant_plugin`; `copilot plugin marketplace add` + `copilot plugin install homeassistant-config@claude-homeassistant-plugins`; acts only when the option changed, so a `/plugin` choice is kept)
6. Install the session picker as `/usr/local/bin/copilot-session-picker`, then the status line (`setup_statusline`: sets `statusLine` and `footer.showCustom` in `~/.copilot/settings.json` only when there is none or it is ours), the approval mode (`setup_permission_mode`), `timelineExpansion: details` when unset so edits show their diff (`setup_copilot_display`), Copilot's instructions (`setup_copilot_instructions`) and skills (`setup_copilot_skills`)
7. Set up `persist-install` and auto-install packages listed in the options; warn about files persisted on an older Alpine release (`check_persisted_alpine_release`)
8. Run `init_commands`
9. Start the image service (7680), the login URL watcher (posts Copilot's device code as an HA notification; skipped when `copilot_github_token` is set) and ttyd (7681). The tmux session starts Copilot with `COPILOT_FLAGS` (`--add-dir /data/uploads`, the `permission_mode` flag, `--model` from `copilot_model`, `copilot_extra_args`) when `auto_launch` is on, otherwise the session picker; both are exported for the picker

## Development Notes

### Local Container Testing
For rapid development and debugging without pushing new versions:

#### Quick Build & Test
```bash
# Build test version
podman build -t local/copilot-terminal:test ./claude-terminal

# Create test directories (/data holds all add-on state, /config is HA's config dir)
mkdir -p /tmp/test-config /tmp/test-data /tmp/test-tmp/.bashio

# Options (optional). bashio::config asks the Supervisor API, not
# /data/options.json, and caches the answer; with no Supervisor, seed that
# cache. List every option: a missing key comes back as the string "null".
cat > /tmp/test-tmp/.bashio/addons.self.options.config.cache << 'OPTIONS'
{"auto_launch": false, "tmux_mouse": false, "working_directory": "",
 "copilot_github_token": "", "permission_mode": "manual", "copilot_model": "",
 "copilot_extra_args": "",
 "copilot_auto_update": true,
 "persistent_apk_packages": [], "persistent_pip_packages": [],
 "init_commands": [], "voice_stt_provider": "", "voice_language": "",
 "statusline": [], "home_assistant_plugin": true}
OPTIONS

# Run test container
# DEV_DIRECT_ACCESS=1: there is no Supervisor to report published ports, so
# without it the web UI refuses non-ingress clients and ttyd binds to loopback
podman run -d --name test-copilot-dev -p 7680:7680 -p 7681:7681 -e DEV_DIRECT_ACCESS=1 \
  -v /tmp/test-config:/config -v /tmp/test-data:/data -v /tmp/test-tmp:/tmp local/copilot-terminal:test

# Check logs
podman logs test-copilot-dev

# Test web interface at http://localhost:7680 (raw ttyd at http://localhost:7681)

# Stop and cleanup
podman stop test-copilot-dev && podman rm test-copilot-dev
```

#### Interactive Testing
```bash
# Test session picker directly
podman run --rm -it local/copilot-terminal:test /opt/scripts/copilot-session-picker.sh

# Execute commands inside running container
podman exec -it test-copilot-dev /bin/bash

# Test script modifications without rebuilding
podman cp ./claude-terminal/scripts/copilot-session-picker.sh test-copilot-dev:/opt/scripts/
podman exec test-copilot-dev chmod +x /opt/scripts/copilot-session-picker.sh
```

#### Development Workflow
1. **Make changes** to scripts or Dockerfile
2. **Rebuild** with `podman build -t local/copilot-terminal:test ./claude-terminal`
3. **Stop/remove** old container: `podman stop test-copilot-dev && podman rm test-copilot-dev`
4. **Start new** container with updated image
5. **Test** changes at http://localhost:7680
6. **Repeat** until satisfied, then commit and push

#### Debugging Tips
- **Check container logs**: `podman logs -f test-copilot-dev` (follow mode)
- **Inspect running processes**: `podman exec test-copilot-dev ps aux`
- **Test individual scripts**: `podman exec test-copilot-dev /opt/scripts/script-name.sh`
- **Volume contents**: `ls -la /tmp/test-data/` to verify persistence

### Production Testing
- **Local Testing**: Use `run-addon` to test on localhost:7681
- **On real Home Assistant**: `scripts/dev-deploy.sh root@homeassistant.local` installs the working tree as a separate local add-on, "Copilot Terminal (dev)" (slug `copilot_terminal_dev`, own `/data`; no version bump needed). See DEVELOPMENT.md
- **Container Health**: Check logs with `podman logs <container-id>`
- **Authentication**: Copilot's browser login can't work in the container (its callback goes to the container's localhost); log in with a device code (session picker option 5, `copilot login --device-code`, or `/login` → GitHub.com → device code), or set `copilot_github_token`. Check `/data/home/.copilot/config.json` for the saved login

### File Conventions
- **Shell Scripts**: Use `#!/usr/bin/with-contenv bashio` for add-on scripts
- **Indentation**: 2 spaces for YAML, 4 spaces for shell scripts
- **Error Handling**: Use `bashio::log.error` for error reporting
- **Permissions**: Credential files must have 600 permissions
- **Option reads**: `run.sh` runs under `set -e`, and on the Alpine 3.24 base `bashio::config` fails (instead of returning empty) when the Supervisor API can't be reached. Give every read assigned to a variable its default as a fallback: `x=$(bashio::config 'key' 'false') || x='false'`

### Key Environment Variables
- `HOME=/data/home`
- `XDG_CONFIG_HOME=/data/.config`, `XDG_CACHE_HOME=/data/.cache`, `XDG_STATE_HOME=/data/.local/state`, `XDG_DATA_HOME=/data/.local/share`
- `GH_CONFIG_DIR=/data/.config/gh`
- `COPILOT_GITHUB_TOKEN` - from `copilot_github_token`, when set
- `COPILOT_AUTO_UPDATE=false` - only with `copilot_auto_update: false` (Copilot then stays on the version in the image)
- `COPILOT_FLAGS` - the flags every launch gets (shell text, evaluated once), exported for the session picker
- `CLAUDE_WORKDIR`, `CLAUDE_LAUNCH_CMD` - the working directory and launch command for the tmux session (internal names kept from Claude Terminal Pro)

### Important Constraints
- No sudo privileges available in development environment
- Add-on targets Home Assistant OS (Alpine Linux base)
- Anything that must survive a restart has to live in `/data` (container filesystem is ephemeral)
- Requires multi-architecture compatibility

## Release Management

### CRITICAL: Always Update Version and Changelog

**When making ANY changes to the add-on, you MUST:**

1. **Bump the version** in `claude-terminal/config.yaml`
   - Patch version (x.x.X) for bug fixes and small changes
   - Minor version (x.X.0) for new features
   - Major version (X.0.0) for breaking changes

2. **Update the changelog** in `claude-terminal/CHANGELOG.md`
   - Add new version section at the TOP of the file
   - Use the format: `## X.X.X` followed by `### Category - Description`
   - Categories: ✨ New Feature, 🐛 Bug Fix, 🛠️ Improvement, 📚 Documentation, 🔧 Technical
   - Include bullet points describing what changed and why

**Example workflow:**
```bash
# 1. Make your code changes
# 2. Bump version in config.yaml (e.g., 1.7.3 → 1.7.4)
# 3. Add changelog entry at the top of CHANGELOG.md
# 4. Commit all changes together
```

**Changelog entry format:**
```markdown
## 1.7.4

### ✨ New Feature - Short Description
- **Bold summary**: Detailed explanation of the change
  - Sub-bullet for additional details
  - Another sub-bullet if needed
```

**DO NOT** commit changes without updating both the version and changelog!

## Persistent Package Management (v1.4.0+)

### CRITICAL: When Users Ask to Install Packages

This section describes how the assistant running inside the add-on (GitHub Copilot CLI) must handle package installs. Copilot gets these rules from `~/.copilot/copilot-instructions.md` (`claude-terminal/copilot/copilot-instructions.md`) and the `persistent-package-manager` skill (`claude-terminal/copilot/skills/`); keep them in line with this section.

**ALWAYS use `persist-install` instead of `apk add` or `pip install` directly!**

When a user asks you to install ANY package (Python, system tools, libraries, etc.), you MUST:

1. **Recognize the intent**: User says "install X", "I need X", "can you add X", etc.
2. **Use persist-install**: NEVER use `apk add` or `pip install` directly
3. **Explain why**: Tell them it will persist across reboots
4. **Verify**: Check that it worked and is available

### Why persist-install?

```bash
# ❌ WRONG - This disappears after reboot!
apk add python3

# ✅ CORRECT - This survives reboots!
persist-install python3
```

**Container Architecture**:
- `apk add` installs to ephemeral container layer (LOST on restart)
- `persist-install` installs to `/data/packages` (PERSISTENT storage)
- `/data` is mounted from Home Assistant and survives all reboots

### Usage Examples

```bash
# Install system packages (Alpine APK)
persist-install python3 py3-pip git vim htop

# Install Python packages
persist-install --python requests pandas numpy

# Install Home Assistant CLI (official ha command)
persist-install --ha-cli

# List installed packages
persist-install --list

# Check help
persist-install --help
```

### How It Works

```
/data/packages/
├── bin/              # Executable binaries (automatically in PATH)
├── lib/              # Shared libraries (LD_LIBRARY_PATH)
└── python/
    └── venv/         # Python virtual environment
        ├── bin/      # Python executables (in PATH)
        └── lib/      # Python packages (site-packages)
```

**Environment Setup**:
- `PATH="/data/packages/bin:/data/packages/python/venv/bin:$PATH"`
- Persistent packages are checked FIRST (highest priority)
- Python venv automatically activated when packages installed

### When User Asks to Install Something

**Example Conversation Flow**:

```
User: "I need Python installed"

Assistant (YOU): "I'll install Python using persist-install so it survives reboots."

[Run]: persist-install python3 py3-pip

[Verify]: python3 --version

Assistant: "Python 3.11.x installed successfully! It's stored in /data/packages
           and will persist across container restarts and reboots."
```

**Another Example**:

```
User: "I want to interact with Home Assistant entities"

Assistant (YOU): "I'll show you how to use the Supervisor API to interact with
                 Home Assistant. Let me install Python requests library."

[Run]: persist-install --python requests

[Show]: curl -H "Authorization: Bearer $SUPERVISOR_TOKEN" \
             http://supervisor/core/api/states | jq '.[0]'

Assistant: "You can interact with Home Assistant using the Supervisor API!
           Check /opt/scripts/ha-api-examples.sh for more examples, or use
           Python's requests library for programmatic access."
```

### Proactive Behavior

**You should proactively use persist-install when:**

1. User mentions needing a package/tool/library
2. User wants to run a command that isn't installed
3. You recommend installing something
4. User asks about package management
5. Error indicates missing package

**Examples of user intent**:
- "install python"
- "I need git"
- "can you add vim?"
- "let's install requests"
- "how do I get pandas?"
- "bash: python: command not found" (error message)

### Common Packages Users Might Request

**System Tools**:
- `git` - Version control
- `vim` / `nano` - Text editors (nano already installed)
- `htop` - Process monitor
- `curl` / `wget` - Download tools (curl already installed)
- `jq` - JSON processor (already installed)
- `sqlite` - SQLite database

**Python Tools**:
- `python3 py3-pip` - Python and package manager
- `requests` - HTTP library for API calls
- `pyyaml` - YAML parser
- `pandas` - Data analysis
- `numpy` - Numerical computing
- `flask` / `fastapi` - Web frameworks
- `jupyter` - Jupyter notebooks

**Home Assistant CLI**:
- `ha` - Official Home Assistant CLI (install with `persist-install --ha-cli`)
  - Downloads from: https://github.com/home-assistant/cli
  - Provides commands: `ha core`, `ha supervisor`, `ha addons`, etc.
  - Alternative: Use Supervisor REST API (`http://supervisor/`) with `$SUPERVISOR_TOKEN`
  - See `scripts/ha-api-examples.sh` for API usage examples

### Auto-Install Configuration

Users can configure packages to auto-install on startup by editing the add-on configuration:

```yaml
persistent_apk_packages:
  - python3
  - py3-pip
  - git
  - vim

persistent_pip_packages:
  - homeassistant-cli
  - requests
```

**When users ask about auto-install**, guide them to:
1. Go to Settings → Add-ons → Copilot Terminal Pro
2. Click Configuration tab
3. Add packages to the lists above
4. Save and restart the add-on

### Troubleshooting

**Package not found after installation**:
```bash
# Check if it's in persistent storage
ls -la /data/packages/bin/

# Verify PATH includes persistent directory
echo $PATH | grep /data/packages

# If PATH is wrong, check if profile script exists
cat /etc/profile.d/persistent-packages.sh

# Source the profile manually if needed (temporary fix)
source /etc/profile.d/persistent-packages.sh

# If the profile script is missing, you're running an old version
# Update to v1.5.2+ which includes the PATH fix
```

**CRITICAL FIX (v1.5.2)**: Previous versions had a bug where persistent packages
were installed correctly but not in the PATH for ttyd bash sessions. This was
fixed by creating `/etc/profile.d/persistent-packages.sh` which is automatically
sourced by all bash sessions. If you installed packages before v1.5.2 and they
don't work, update to the latest version and restart the add-on.

**Python import errors**:
```bash
# Activate venv manually if needed
source /data/packages/python/venv/bin/activate

# Check installed packages
pip list
```

**Check disk usage**:
```bash
# See how much space packages use
du -sh /data/packages
```

### IMPORTANT REMINDERS

1. **NEVER use `apk add` for user-requested packages** - Always use `persist-install`
2. **ALWAYS verify after installation** - Run `--version` or test command
3. **EXPLAIN persistence** - Tell users packages will survive reboots
4. **BE PROACTIVE** - Install packages without being explicitly asked if user needs them
5. **CHECK FIRST** - Use `which` or `command -v` to see if already installed

### Example: Complete Installation Flow

```bash
# User asks: "I want to do data analysis with Python"

# Step 1: Install Python and pip
persist-install python3 py3-pip

# Step 2: Install data science packages
persist-install --python pandas numpy matplotlib jupyter

# Step 3: Verify installations
python3 --version
pip list | grep pandas

# Step 4: Inform user
echo "All set! You can now use Python for data analysis."
echo "Packages installed: pandas, numpy, matplotlib, jupyter"
echo "These will persist across reboots."
```

### Documentation Reference

For comprehensive details, see: `claude-terminal/PERSISTENT_PACKAGES.md`
