<div align="center">

<img src="claude-terminal/logo.png" alt="Copilot Terminal Pro" width="120" />

# Copilot Terminal Pro for Home Assistant

**GitHub Copilot CLI inside your Home Assistant sidebar.** A browser terminal with the tools you need for HA work, a session that survives restarts, and a side panel to see, check and undo what Copilot changed.

> A fork of [ESJavadex/claude-code-ha](https://github.com/ESJavadex/claude-code-ha) (Claude Terminal Pro) that runs GitHub Copilot CLI instead of Claude Code. It has its own slug, name, sidebar entry and data, so it can be installed next to Claude Terminal Pro. Unofficial: not affiliated with GitHub.

[![Add-on version](https://img.shields.io/badge/dynamic/yaml?url=https%3A%2F%2Fraw.githubusercontent.com%2Fherszcik%2Fcopilot-terminal-pro%2Fmain%2Fclaude-terminal%2Fconfig.yaml&query=%24.version&label=add-on&color=1f6feb)](claude-terminal/CHANGELOG.md)
[![License: MIT](https://img.shields.io/badge/license-MIT-3fb950)](LICENSE)
[![Architectures](https://img.shields.io/badge/arch-amd64%20%7C%20aarch64-8957e5)](#architecture-support)

[![Open your Home Assistant instance and show the add add-on repository dialog with a specific repository URL pre-filled.](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fherszcik%2Fcopilot-terminal-pro)

**[📖 Documentation](claude-terminal/DOCS.md)** · **[Changelog](claude-terminal/CHANGELOG.md)** · **[Development guide](DEVELOPMENT.md)**

![The terminal with the Files sidebar (screenshot from Claude Terminal Pro)](docs/images/files-sidebar.jpg)

</div>

## What's new

- **3.0.0: Copilot Terminal Pro.** The add-on now runs GitHub Copilot CLI only. Claude Code is gone, and every panel feature works with Copilot: file paste, voice input, the Files sidebar and Changes tab, the phone keys and the Home Assistant status line (now with the AI credits a session used). Log in with a device code that also arrives as a Home Assistant notification, or with a token. The Home Assistant plugin is installed into Copilot and checks every YAML file it writes. New option `copilot_auto_update`.
- **New slug, new add-on.** 3.0.0 is installed as a separate add-on with its own `/data`: log in again and copy your options across, renaming `auto_launch_claude` to `auto_launch` and `dangerously_skip_permissions: true` to `permission_mode: allow-all`. See [Coming From 2.6.x](claude-terminal/DOCS.md#coming-from-26x).
- **2.6.x: Claude + Copilot Terminal** had Claude Code and Copilot side by side. It stays available on the [`claude-plus-copilot`](https://github.com/herszcik/copilot-terminal-pro/tree/claude-plus-copilot) branch.

Full history, including Claude Terminal Pro's, in the [changelog](claude-terminal/CHANGELOG.md).

## Install

You need a GitHub Copilot subscription (Free, Pro, Pro+, Business or Enterprise). An organization can turn Copilot CLI off by policy, and every prompt uses your plan's AI credits.

1. Click the button above, or go to **Settings → Add-ons → Add-on Store → ⋮ → Repositories** and add `https://github.com/herszcik/copilot-terminal-pro`
2. Install **Copilot Terminal Pro** and start it
3. Open **Copilot Terminal** from the sidebar and log in with a device code: `/login` → GitHub.com → **Sign in with a device code**, or option 5 in the session picker

Copilot's browser login can't work inside the container, so use the device code. Its link and code also show up as a Home Assistant notification (and in the Companion app). Or set `copilot_github_token` and skip the login.

## Features

**Terminal**
- GitHub Copilot CLI in a web terminal embedded in the HA sidebar, starting in `/config`
- A persistent tmux session: close the tab or restart HA Core and you reattach to the same session
- An optional session picker: new, continue, resume, custom flags, Copilot login, `gh` login, update, bash
- Copy and paste that work: mouse selection, **Copy** and **Copy link** buttons, swipe to scroll on touch screens
- Paste, drop or upload images and other files (PDFs, text, YAML, logs…) for Copilot to read
- On phones, a row of the keys a terminal needs above the on-screen keyboard
- [Voice input](claude-terminal/DOCS.md#voice-input): dictate, review, then insert at the prompt without sending. Uses your Home Assistant speech-to-text engine where the browser has none (Firefox, some Companion app WebViews)
- A [status line](claude-terminal/DOCS.md#home-assistant-status-line) under Copilot's prompt: model, context, AI credits used, and anything in the home that needs a look

**Files sidebar**
- A read-only tree of `/config` with previews. **Insert path** types a file's path at the prompt
- **Recent changes**: files changed in the last hour, day or week
- **± Changes**: a coloured diff of everything changed since the last checkpoint, with **Revert file** and **Accept all changes** (local git, never pushed)
- **✓ Check HA configuration** runs `ha core check`

<img src="docs/images/changes-diff.png" alt="The Changes tab showing a diff" width="700" />

**Home Assistant tooling**
- The `ha` and `gh` CLIs, git, Python 3, Node.js, jq, yq, vim, nano and tree are included
- Access to the Supervisor and Core APIs, plus personal instructions and a skill that tell Copilot how to work in the add-on

**Persistence**
- Login, settings, sessions and packages live in the add-on's `/data` and survive restarts and updates
- `persist-install` for APK and pip packages that survive reboots, plus auto-install lists in the config
- `init_commands` to start your own scripts or services on every boot
- Copilot updates itself (`copilot_auto_update`), or stays on the version in the image
- Lean backups: caches, Copilot's downloaded versions and logs are left out

## Configuration

| Option | Default | What it does |
| --- | --- | --- |
| `auto_launch` | `true` | Start Copilot straight away, or show the session picker |
| `working_directory` | `/config` | Folder the terminal and Copilot start in |
| `copilot_github_token` | empty | Fine-grained token with the Copilot Requests permission, instead of the device login |
| `permission_mode` | `manual` | Approval mode sessions start in: `manual`, `assisted` (an AI check approves what it judges safe) or `allow-all` (no prompts; read [Security](#security) first). `/permissions` changes it in a session |
| `copilot_model` | empty | Model sessions start with, e.g. `gpt-6.1-sol` (empty is Copilot's default). `/model` lists them and switches in a session |
| `copilot_extra_args` | empty | Extra flags for every launch, e.g. `--autopilot` (quoting works) |
| `copilot_auto_update` | `true` | Let Copilot download newer versions of itself; off stays on the version in the image |
| `tmux_mouse` | `false` | tmux mouse mode. Keep it off for native browser copy and paste |
| `persistent_apk_packages` | `[]` | Alpine packages installed on every start |
| `persistent_pip_packages` | `[]` | Python packages installed on every start |
| `init_commands` | `[]` | Shell commands run on every start, after packages (120 s each) |
| `voice_stt_provider` | empty | Home Assistant speech-to-text engine for Voice Input, e.g. `stt.faster_whisper`. See [Voice Input](claude-terminal/DOCS.md#voice-input) |
| `voice_language` | empty | Language for Voice Input, e.g. `de` (empty uses your browser's language) |
| `statusline` | `[]` | Pieces of the status bar under the prompt, in order (empty is the default, `off` removes it). See [DOCS.md](claude-terminal/DOCS.md#home-assistant-status-line) |
| `home_assistant_plugin` | `true` | Install and enable the bundled Home Assistant plugin in Copilot. See [DOCS.md](claude-terminal/DOCS.md#home-assistant-plugin) |

```yaml
auto_launch: true
working_directory: /config
persistent_apk_packages:
  - ripgrep
persistent_pip_packages:
  - httpx
init_commands:
  - nohup /config/scripts/my-bridge.sh > /config/scripts/bridge.log 2>&1 &
```

Every option is explained in [DOCS.md](claude-terminal/DOCS.md).

## Quick start

```bash
copilot                                # interactive session
copilot -p "How do I turn on the porch light at sunset?"   # one-off answer
persist-install ripgrep                # survives restarts
persist-install --python httpx
ha core check                          # or the button in the sidebar
```

## Security

This add-on gives Copilot a lot of power by design. It runs as root in its container, can write anywhere in `/config`, and can call the Supervisor and Home Assistant APIs.

- **Any signed-in Home Assistant user can reach it**, not only admins. That's how ingress works in HA. Treat every account on your instance as trusted while it's installed.
- **Ports 7680 and 7681 are closed by default.** Opening one gives anyone on your network a root shell with no login.
- **The web UI only accepts Home Assistant's ingress proxy**, and ttyd listens only inside the container.
- **The sidebar is limited to `/config`.** Your Copilot login in `/data` can't be browsed. Files and Recent are read-only. Changes only writes when you click Revert, Accept or Start tracking, and never pushes.
- **`permission_mode: allow-all` removes the last human check.** A prompt injection in any file or page Copilot reads could change your config without asking.

More in [DOCS.md → Security](claude-terminal/DOCS.md#security).

## Architecture support

| Architecture | GitHub Copilot CLI | Home Assistant CLI | GitHub CLI |
| --- | --- | --- | --- |
| `amd64` | native (musl), latest | latest | latest |
| `aarch64` | native (musl), latest | latest | latest |

32-bit ARM (`armv7`) was dropped in 2.3.9: Home Assistant itself stopped shipping for it after 2025.11.

The target architecture is resolved from Home Assistant's `BUILD_ARCH` build argument, so the image builds correctly on each device without relying on BuildKit-specific variables.

## Troubleshooting

- **Typing lags, then catches up.** That comes from Home Assistant's ingress proxy, not the add-on. See [DOCS.md](claude-terminal/DOCS.md#typing-lags-or-pauses-for-a-few-seconds-then-catches-up).
- **Logging in fails.** Use the device code, not the browser login. See [DOCS.md → Logging In](claude-terminal/DOCS.md#logging-in).
- **Anything else:** check the add-on log and [open an issue](https://github.com/herszcik/copilot-terminal-pro/issues).

## Home Assistant plugin, included

The add-on ships the **[homeassistant-config](https://github.com/ESJavadex/claude-homeassistant-plugins)** plugin, a Claude Code plugin that Copilot CLI runs, and installs it into Copilot at the first start, with no network needed. It teaches Copilot current Home Assistant syntax, checks every YAML file Copilot writes or edits against the version you run, and adds the `ha-check`, `ha-upgrade` and `ha-find-duplicates` skills. Turn it off with the `home_assistant_plugin` option or with `/plugin` inside Copilot; updates keep your choice. See [DOCS.md](claude-terminal/DOCS.md#home-assistant-plugin).

## Community tools

- **[ha-ws-client-go](https://github.com/schoolboyqueue/home-assistant-blueprints/tree/main/scripts/ha-ws-client-go)** by [@schoolboyqueue](https://github.com/schoolboyqueue) — lightweight Go CLI for the Home Assistant WebSocket API. Gives an assistant direct access to entity states, service calls, automation traces, and real-time monitoring. Single binary, no dependencies.

- **[claude-statusline](https://github.com/susomejias/claude-statusline)** by [@susomejias](https://github.com/susomejias) — a minimal Claude Code status line with context window, rate limits, git info and session stats. The add-on's [Home Assistant status line](claude-terminal/DOCS.md#home-assistant-status-line) is based on its style.

## Contributors

This add-on is built on the work of the people who sent fixes, tested releases and wrote detailed bug reports for Claude Terminal Pro and the original Claude Terminal. Thank you all. 💙

<table>
  <tr>
    <td align="center"><a href="https://github.com/nsleigh"><img src="https://github.com/nsleigh.png?size=100" width="80" alt="nsleigh" /><br /><sub><b>nsleigh</b></sub></a></td>
    <td align="center"><a href="https://github.com/PeterLinuxOSS"><img src="https://github.com/PeterLinuxOSS.png?size=100" width="80" alt="PeterLinuxOSS" /><br /><sub><b>PeterLinuxOSS</b></sub></a></td>
    <td align="center"><a href="https://github.com/mmackenzie2026"><img src="https://github.com/mmackenzie2026.png?size=100" width="80" alt="mmackenzie2026" /><br /><sub><b>mmackenzie2026</b></sub></a></td>
    <td align="center"><a href="https://github.com/miczu71"><img src="https://github.com/miczu71.png?size=100" width="80" alt="miczu71" /><br /><sub><b>miczu71</b></sub></a></td>
    <td align="center"><a href="https://github.com/RobSlabaugh"><img src="https://github.com/RobSlabaugh.png?size=100" width="80" alt="RobSlabaugh" /><br /><sub><b>RobSlabaugh</b></sub></a></td>
    <td align="center"><a href="https://github.com/owine"><img src="https://github.com/owine.png?size=100" width="80" alt="owine" /><br /><sub><b>owine</b></sub></a></td>
    <td align="center"><a href="https://github.com/heytcass"><img src="https://github.com/heytcass.png?size=100" width="80" alt="heytcass" /><br /><sub><b>heytcass</b></sub></a></td>
  </tr>
</table>

<a href="https://github.com/ESJavadex/claude-code-ha/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=ESJavadex/claude-code-ha" alt="Contributors to Claude Terminal Pro" />
</a>

- [@nsleigh](https://github.com/nsleigh) carried the project through the 2.1.x series: the session picker update option, paste in the terminal, security hardening, offline startup, smaller backups, the login notification, the new launch options and a build that can't hang.
- [@PeterLinuxOSS](https://github.com/PeterLinuxOSS) made copying out of the terminal work, with touch-device copy and swipe scrolling.
- [@mmackenzie2026](https://github.com/mmackenzie2026) fixed `persist-install` so packages really persist.
- [@miczu71](https://github.com/miczu71), [@RobSlabaugh](https://github.com/RobSlabaugh), [@owine](https://github.com/owine) and [@martinboksa](https://github.com/martinboksa) sent earlier fixes and ideas.
- [@susomejias](https://github.com/susomejias) designed [claude-statusline](https://github.com/susomejias/claude-statusline), the look the Home Assistant status line is based on.
- [@heytcass](https://github.com/heytcass) (Tom Cassady) created the original [Claude Terminal add-on](https://github.com/heytcass/home-assistant-addons) this project is forked from.

Want to help? PRs are welcome. Smaller, focused ones get reviewed fastest. See the [development guide](DEVELOPMENT.md) to build and test locally.

## License

MIT, the same as the original. See [LICENSE](LICENSE).

## About the original author

Claude Terminal Pro, which this add-on is forked from, is maintained by **Javier Santos** ([@ESJavadex](https://github.com/ESJavadex)) — AI consultant and founder of [Javadex](https://www.javadex.es/), where he helps companies run private AI platforms. More AI + Home Assistant content (in Spanish) on the [Javadex blog](https://www.javadex.es/blog).

Copilot Terminal Pro is maintained by [@herszcik](https://github.com/herszcik).
