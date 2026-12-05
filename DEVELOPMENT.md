# Development Guide

This guide covers local development and testing workflows for the Copilot Terminal Pro add-on. Its source lives in `claude-terminal/`, a folder name kept from Claude Terminal Pro.

## GitHub Actions checks

Every pull request and push to `main` runs shell lint, metadata validation,
JavaScript syntax checks, regression suites, npm audit and workflow validation
with actionlint. CI then builds all architectures listed in the add-on manifest,
amd64 and aarch64, each on a native runner. Each image must run its
packaged tools and start the image service successfully. Failed container checks
upload diagnostics for seven days. CI does not publish or deploy images.

The same workflow can be started from **Actions → CI → Run workflow** and runs
weekly to detect breakage from upstream packages and base images. Superseded runs
on the same branch/PR are cancelled. Dependabot opens weekly updates for Actions
and the image service's npm dependencies; updates still go through these checks.

To add another supported architecture, update the add-on metadata and the
platform/runner mapping in `scripts/ci-build-matrix.py`.

The Dockerfile pins Home Assistant's multi-architecture base and defines the
OCI labels. Supervisor supplies `BUILD_VERSION` from `config.yaml`; CI takes
the same version from the manifest and checks it on each built image. Local
builds without that argument use the version label `dev`. There is no
`build.yaml` to maintain.

The regression suites run locally with `tests/run-tests.sh`. The browser tests
in `tests/browser/` use Playwright (`npm install && npm test` there).

## Local Container Testing

### Prerequisites

- **Podman** (or Docker) installed
- **Git** repository cloned locally
- **NixOS development environment** (optional, for `nix develop`)

### Quick Start Testing

The fastest way to test changes without publishing new versions:

```bash
# 1. Build test container
podman build \
  -t local/copilot-terminal:test ./claude-terminal

# 2. Create test directories (/data holds all add-on state)
mkdir -p /tmp/test-config /tmp/test-data /tmp/test-tmp/.bashio

# 3. Options (optional). bashio reads them from the Supervisor API and caches
#    the answer; with no Supervisor, seed that cache. List every option you
#    need: a missing key comes back as the string "null".
echo '{"auto_launch": false, "copilot_auto_update": false}' \
  > /tmp/test-tmp/.bashio/addons.self.options.config.cache

# 4. Run test container. DEV_DIRECT_ACCESS=1 lets the browser reach the
#    ports without ingress.
podman run -d --name test-copilot-dev \
  -p 7680:7680 -p 7681:7681 -e DEV_DIRECT_ACCESS=1 \
  -v /tmp/test-config:/config -v /tmp/test-data:/data -v /tmp/test-tmp:/tmp \
  local/copilot-terminal:test

# 5. Check startup logs
podman logs test-copilot-dev

# 6. Test in browser: http://localhost:7680 (raw ttyd at http://localhost:7681)

# 7. Clean up when done
podman stop test-copilot-dev && podman rm test-copilot-dev
```

See [CLAUDE.md](CLAUDE.md#quick-build--test) for an options cache that lists
every option.

### Development Workflow

#### 1. Iterative Development

```bash
# Make changes to code
vim claude-terminal/scripts/copilot-session-picker.sh

# Rebuild image
podman build \
  -t local/copilot-terminal:test ./claude-terminal

# Stop old container
podman stop test-copilot-dev && podman rm test-copilot-dev

# Start new container with changes
podman run -d --name test-copilot-dev -p 7680:7680 -p 7681:7681 -e DEV_DIRECT_ACCESS=1 \
  -v /tmp/test-config:/config -v /tmp/test-data:/data -v /tmp/test-tmp:/tmp \
  local/copilot-terminal:test

# Test changes
open http://localhost:7680
```

#### 2. Hot-reload Script Testing

For script changes without full rebuilds:

```bash
# Copy updated script to running container
podman cp ./claude-terminal/scripts/copilot-session-picker.sh \
  test-copilot-dev:/usr/local/bin/copilot-session-picker

# Make executable
podman exec test-copilot-dev chmod +x /usr/local/bin/copilot-session-picker

# Test directly
podman exec -it test-copilot-dev copilot-session-picker
```

### Testing Scenarios

#### Session Picker Testing

```bash
# Test with auto-launch disabled (the picker shows first)
echo '{"auto_launch": false}' > /tmp/test-tmp/.bashio/addons.self.options.config.cache

# Test with auto-launch enabled (the default)
rm /tmp/test-tmp/.bashio/addons.self.options.config.cache

# Test without the update option (copilot_auto_update off)
echo '{"copilot_auto_update": false}' > /tmp/test-tmp/.bashio/addons.self.options.config.cache
```

Restart the container after changing the options.

#### Authentication Testing

```bash
# Start with a clean Copilot login
rm -rf /tmp/test-data/home/.copilot

# Log in with a device code (the browser login can't reach the container)
podman exec -it test-copilot-dev copilot login --device-code

# Or test a token instead of the login
echo '{"copilot_github_token": "github_pat_..."}' > /tmp/test-tmp/.bashio/addons.self.options.config.cache
```

Without a Supervisor, the login watcher can't post its notification; its log
lines still show in `podman logs`.

#### Multi-session Testing

```bash
# Run multiple containers on different ports
podman run -d --name test-copilot-dev-8681 -p 8681:7681 -e DEV_DIRECT_ACCESS=1 -v /tmp/test-data-2:/data local/copilot-terminal:test
podman run -d --name test-copilot-dev-9681 -p 9681:7681 -e DEV_DIRECT_ACCESS=1 -v /tmp/test-data-3:/data local/copilot-terminal:test
```

### Debugging Techniques

#### Container Inspection

```bash
# Follow logs in real-time
podman logs -f test-copilot-dev

# Execute shell inside container
podman exec -it test-copilot-dev /bin/bash

# Check running processes
podman exec test-copilot-dev ps aux

# Inspect environment variables
podman exec test-copilot-dev env | grep -E 'COPILOT|XDG|HOME'
```

#### Script Debugging

```bash
# Test session picker with debug output
podman exec -it test-copilot-dev bash -x /opt/scripts/copilot-session-picker.sh

# Test the installed picker
podman exec -it test-copilot-dev /usr/local/bin/copilot-session-picker

# Check file permissions and locations
podman exec test-copilot-dev ls -la /opt/scripts/
podman exec test-copilot-dev ls -la /data/home/.copilot/
```

#### Network Testing

```bash
# Test web endpoint
curl -I http://localhost:7681

# Test WebSocket connection
curl --include --no-buffer \
  --header "Connection: Upgrade" \
  --header "Upgrade: websocket" \
  --header "Sec-WebSocket-Key: SGVsbG8sIHdvcmxkIQ==" \
  --header "Sec-WebSocket-Version: 13" \
  http://localhost:7681/ws
```

### Performance Testing

#### Resource Usage

```bash
# Monitor container resources
podman stats test-copilot-dev

# Check container size
podman images local/copilot-terminal:test

# Inspect layers
podman history local/copilot-terminal:test
```

#### Load Testing

```bash
# Multiple concurrent connections
for i in {1..5}; do
  curl http://localhost:7681 &
done
wait
```

### Common Issues & Solutions

#### Port Already In Use
```bash
# Find and kill process using port 7681
sudo lsof -ti:7681 | xargs kill -9

# Or use different port
podman run -d --name test-copilot-dev -p 7682:7681 -e DEV_DIRECT_ACCESS=1 -v /tmp/test-data:/data local/copilot-terminal:test
```

#### Volume Mount Issues
```bash
# Ensure directories exist and have correct permissions
mkdir -p /tmp/test-config /tmp/test-data
chmod 755 /tmp/test-config /tmp/test-data

# Check SELinux labels (if applicable)
ls -laZ /tmp/test-config/ /tmp/test-data/
```

#### Build Cache Issues
```bash
# Force rebuild without cache
podman build --no-cache \
  -t local/copilot-terminal:test ./claude-terminal

# Clean up unused images
podman image prune
```

### Cleanup Commands

#### Clean Up Test Environment
```bash
# Stop and remove test containers
podman stop test-copilot-dev && podman rm test-copilot-dev

# Remove test data
rm -rf /tmp/test-config /tmp/test-data* /tmp/test-tmp

# Clean up test images
podman rmi local/copilot-terminal:test
```

#### Full System Cleanup
```bash
# Remove all stopped containers
podman container prune

# Remove unused images
podman image prune

# Remove unused volumes
podman volume prune
```

## Testing on a Real Home Assistant (`scripts/dev-deploy.sh`)

Some things only happen on real Home Assistant: ingress, the login
notification, options from the UI, backups. To test them without a version
bump, a push or a release, install the working tree as a separate local
add-on, **Copilot Terminal (dev)**:

```bash
scripts/dev-deploy.sh root@homeassistant.local
```

The script copies `claude-terminal/` to `/addons/copilot-terminal-dev` over
SSH, then runs `ha store reload` and installs it (first time) or updates it.
HA builds the image on the box, which takes a few minutes.

- **It needs an SSH add-on**: Advanced SSH & Web Terminal or the official
  Terminal & SSH. Both mount `/addons` and have the `ha` CLI. Log in as a
  user that can write to `/addons` (in Advanced SSH, set `username: root`).
  If the add-on doesn't listen on port 22, use the URI form, e.g.
  `scripts/dev-deploy.sh ssh://root@homeassistant.local:2222`, or a Host
  entry in `~/.ssh/config`. You can set `DEV_DEPLOY_TARGET` instead of
  passing the target every time.
- **It can't touch the real add-on**: the copy's slug is `copilot_terminal_dev`,
  so it has its own `/data` and its own sidebar panel. Log in to Copilot once
  in it, and set its options in Settings → Add-ons → Copilot Terminal (dev).
- **Every deploy is an update**: the version becomes
  `<version>-dev.<commit>.<timestamp>`, so uncommitted edits are picked up
  too. No version bump or changelog entry is needed until the change is
  ready to release.
- **It only runs when you start it**: the first install doesn't start it, and
  it is set not to start with Home Assistant (`boot: manual`). Open it in
  Settings → Add-ons, set options, and start it. Later deploys restart it if
  it is running.
- `--copy-only` skips the `ha` step (then use Add-on Store → ⋮ → Check for
  updates). With no target, the script only builds `dist/copilot-terminal-dev/`,
  which you can copy through the Samba `addons` share instead.
- HA may briefly show an update for the dev add-on that then says none is
  available. The script reloads the store just before updating, and HA's
  update entity can catch the new version in between. It clears the next
  time HA polls the Supervisor, within a few minutes.
- Each installed copy posts its login notification under an ID that includes
  its container hostname, so the dev add-on and the real one don't clear each
  other's notification.

Remove it when done: uninstall it in HA, then
`ssh root@homeassistant.local rm -rf /addons/copilot-terminal-dev`.

## Production Deployment

Once testing is complete:

```bash
# Update version in config.yaml and add a CHANGELOG.md entry
vim claude-terminal/config.yaml claude-terminal/CHANGELOG.md

# Commit changes
git add .
git commit -m "feature: description of changes"

# Push to main branch
git push origin main
```

Home Assistant users see the new version once it is on `main`, and their
Supervisor builds the image on the device.

## Advanced Testing

### Integration with Home Assistant

```bash
# Test with real Home Assistant config structure
mkdir -p /tmp/ha-config/.storage /tmp/ha-data /tmp/ha-tmp/.bashio
echo '{"auto_launch": false}' > /tmp/ha-tmp/.bashio/addons.self.options.config.cache

podman run -d --name test-ha-copilot -p 7680:7680 -p 7681:7681 -e DEV_DIRECT_ACCESS=1 \
  -v /tmp/ha-config:/config -v /tmp/ha-data:/data -v /tmp/ha-tmp:/tmp \
  local/copilot-terminal:test
```

### Cross-Platform Testing

```bash
# Test different base images. Home Assistant Supervisor always passes BUILD_ARCH;
# reproduce that locally so the Dockerfile resolves the right architecture. For a
# real cross-build add --platform so the emulated toolchain matches.
podman build --platform linux/arm64 \
  --build-arg BUILD_ARCH=aarch64 \
  -t local/copilot-terminal:arm64 ./claude-terminal
```
