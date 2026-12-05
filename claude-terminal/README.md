# Copilot Terminal Pro for Home Assistant

GitHub Copilot CLI inside your Home Assistant sidebar: a browser terminal with the tools you need for HA work, a session that survives restarts, and a side panel to see, check and undo what Copilot changed.

![Copilot Terminal Pro screenshot](screenshot.png)

*The terminal panel (screenshot from Claude Terminal Pro, which this add-on is based on)*

> **Fork Attribution:** This is a fork of [ESJavadex/claude-code-ha](https://github.com/ESJavadex/claude-code-ha) (Claude Terminal Pro, maintained by Javier Santos, [@esjavadex](https://github.com/esjavadex)) that runs GitHub Copilot CLI instead of Claude Code. Claude Terminal Pro is itself an enhanced fork of [heytcass/home-assistant-addons](https://github.com/heytcass/home-assistant-addons) by Tom Cassady. Both add-ons can be installed side by side. Unofficial: not affiliated with GitHub.

📖 **Full documentation:** every option, the panel's features, security and troubleshooting. In Home Assistant, open the **Documentation** tab at the top of this page; on GitHub, see [DOCS.md](DOCS.md).

## Features

**Terminal**
- GitHub Copilot CLI in a web terminal in the sidebar, starting in `/config`
- A persistent tmux session: close the tab or restart Home Assistant Core and you reattach to the same session
- An optional session picker: new, continue, resume, custom flags, Copilot login, `gh` login, update, bash
- Log in with a device code, posted as a Home Assistant notification with the link and the code, or use a token
- Copy and paste that work, including on phones, with a row of terminal keys above the on-screen keyboard
- Paste, drop or upload images and other files (PDFs, text, YAML, logs…) for Copilot to read
- Voice input through your Home Assistant speech-to-text engine
- A status line under Copilot's prompt: context, AI credits used, and anything in the home that needs a look
- The Home Assistant plugin, preinstalled: current HA syntax, a check of every YAML file Copilot writes, and the `ha-check`, `ha-upgrade` and `ha-find-duplicates` skills

**Files sidebar**
- A read-only tree of `/config` with previews, and the files changed in the last hour, day or week
- **± Changes**: everything changed since the last checkpoint, with **Revert file** and **Accept all changes** (local git, never pushed)
- **✓ Check HA configuration** runs `ha core check` before you restart

**Home Assistant tooling**
- The `ha` and `gh` CLIs, git, Python 3, Node.js, jq, yq, vim, nano and tree
- Access to the Supervisor and Core APIs, with instructions that tell Copilot how to use them

**Persistence**
- Your login, settings, sessions and packages live in the add-on's own `/data` and survive restarts and updates
- `persist-install` for Alpine and pip packages that survive reboots, plus lists in the options to install them on every start
- `init_commands` to start your own scripts or services on every boot
- Lean backups: caches, Copilot's downloaded versions and logs are left out

## Installation

You need a GitHub Copilot subscription (Free, Pro, Pro+, Business or Enterprise). An organization can turn Copilot CLI off by policy, and every prompt uses your plan's AI credits.

1. Go to **Settings → Add-ons → Add-on Store → ⋮ → Repositories** and add `https://github.com/herszcik/copilot-terminal-pro`
2. Install **Copilot Terminal Pro** and start it
3. Open **Copilot Terminal** from the sidebar and log in to Copilot with a device code: `/login` → GitHub.com → **Sign in with a device code**, or option 5 in the session picker

The link and code also show up as a Home Assistant notification (and in the Companion app). The browser login option doesn't work inside the add-on.

**Coming from Claude + Copilot Terminal (2.6.x)?** 3.0.0 is a new add-on with its own data: install it, log in again and copy your options across (Configuration → Edit in YAML), renaming `auto_launch_claude` to `auto_launch` and `dangerously_skip_permissions: true` to `permission_mode: allow-all`. See the Documentation tab.

## Configuration

It works without changing anything. Each option has a description in the **Configuration** tab, and the Documentation tab covers them in detail. The main ones:

- **Start-up:** `auto_launch` (or show the session picker), `working_directory`, `copilot_model`, `copilot_extra_args`
- **Login:** `copilot_github_token`, a fine-grained token with the Copilot Requests permission instead of the device login
- **Permissions:** `permission_mode`: `manual` (default), `assisted` or `allow-all` (no prompts; read Security first)
- **Updates:** `copilot_auto_update` lets Copilot update itself (on by default)
- **Packages:** `persistent_apk_packages`, `persistent_pip_packages` and `init_commands`, run on every start
- **Panel:** `statusline`, `voice_stt_provider`, `voice_language` and `tmux_mouse`
- **Home Assistant plugin:** `home_assistant_plugin` (on by default), the bundled plugin that teaches Copilot current HA syntax and checks the YAML it writes

## Security

This add-on gives Copilot a lot of power by design. It runs as root in its container, can write anywhere in `/config`, and can call the Supervisor and Home Assistant APIs.

- ⚠️ **Any signed-in Home Assistant user can reach it**, not only admins. That's how ingress works in Home Assistant. Treat every account on your instance as trusted while it's installed.
- 🔒 **Ports 7680 and 7681 are closed by default.** Both serve a root shell with no login, so opening one gives that shell to anyone who can reach the port.
- 🔒 **Only Home Assistant's ingress proxy can reach the panel**, and ttyd listens only inside the container.
- ⚠️ **`permission_mode: allow-all` removes the last human check.** A prompt injection in any file or page Copilot reads could change your config without asking.

More in [DOCS.md → Security](DOCS.md#security).

## Troubleshooting

- **The terminal doesn't load:** check the add-on's **Log** tab, then restart the add-on.
- **Typing lags, then catches up:** that comes from Home Assistant's ingress proxy, not the add-on. See [DOCS.md](DOCS.md#typing-lags-or-pauses-for-a-few-seconds-then-catches-up).
- **Logging in fails:** use the device code, not the browser login. See [DOCS.md → Logging In](DOCS.md#logging-in).
- **Anything else:** [open an issue](https://github.com/herszcik/copilot-terminal-pro/issues).

## Useful Links

- [GitHub Copilot CLI](https://github.com/github/copilot-cli)
- [GitHub Copilot plans](https://github.com/features/copilot/plans)
- [Changelog](CHANGELOG.md)
- [Developing the add-on](../DEVELOPMENT.md)

## Credits

**Original Creator:** Tom Cassady ([@heytcass](https://github.com/heytcass)) - Created the initial Claude Terminal add-on
**Claude Terminal Pro:** Javier Santos ([@esjavadex](https://github.com/esjavadex)) - Added persistent package management and many enhancements
**Copilot Terminal Pro:** [@herszcik](https://github.com/herszcik) - Moved the add-on to GitHub Copilot CLI

## License

This project is licensed under the MIT License - see the [LICENSE](../LICENSE) file for details.
