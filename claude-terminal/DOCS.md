# Copilot Terminal Pro

A terminal for GitHub Copilot CLI in Home Assistant, with persistent login and packages, file paste and Home Assistant tooling.

## About

Copilot Terminal Pro is a fork of [Claude Terminal Pro](https://github.com/ESJavadex/claude-code-ha) (itself an enhanced fork of the original Claude Terminal add-on) that runs [GitHub Copilot CLI](https://github.com/github/copilot-cli) instead of Claude Code. It gives you a web-based terminal in the Home Assistant sidebar with Copilot, the `ha` and `gh` CLIs and persistent package management, so you can work on your configuration with Copilot straight from your dashboard.

It is unofficial and not affiliated with GitHub.

## Installation

You need a GitHub Copilot subscription: Free, Pro, Pro+, Business or
Enterprise. An organization can turn Copilot CLI off by policy. Every prompt
uses your plan's AI credits (premium requests on older plans). See
[GitHub Copilot CLI](https://github.com/github/copilot-cli).

1. Add this repository to your Home Assistant add-on store:
   - Go to Settings → Add-ons → Add-on Store
   - Click the menu (⋮) and select Repositories
   - Add: `https://github.com/herszcik/copilot-terminal-pro`
2. Install the Copilot Terminal Pro add-on
3. Start the add-on
4. Click "OPEN WEB UI", or **Copilot Terminal** in the sidebar
5. On first use, log in to Copilot with a device code (see [Logging In](#logging-in))

### Coming From 2.6.x

Up to 2.6.3 this add-on was **Claude + Copilot Terminal**, with Claude Code
and Copilot side by side. 3.0.0 has a new slug, so Home Assistant treats it as
a new add-on with its own empty `/data`:

- Install **Copilot Terminal Pro** as above and log in to Copilot again
- Copy your options across: in the old add-on open **Configuration → ⋮ → Edit
  in YAML**, copy, and paste into the new one, renaming these:

| 2.6.x option | 3.0.0 |
| --- | --- |
| `auto_launch_claude` | `auto_launch` |
| `dangerously_skip_permissions: true` | `permission_mode: allow-all` |
| `claude_code_oauth_token`, `enable_remote_control`, `claude_extra_args`, `use_persistent_claude`, `auto_update_claude_on_start`, `default_assistant` | Removed |

- Packages installed with `persist-install` are not copied: list them in
  `persistent_apk_packages` and `persistent_pip_packages`, or install them
  again
- Uninstall the old add-on when you no longer need it. Version 2.6.3 stays
  available on the
  [`claude-plus-copilot`](https://github.com/herszcik/copilot-terminal-pro/tree/claude-plus-copilot)
  branch

## Configuration

The add-on offers several configuration options:

### Auto Launch
- **Default**: `auto_launch: true`
- When enabled, Copilot starts as soon as you open the terminal
- When disabled, shows the interactive [session picker](#session-picker) first

### Working Directory
- **Default**: empty (starts in `/config`)
- The folder the terminal and Copilot start in, e.g. `/config/my_repo`
- Copilot asks once per folder whether you trust it. Choose **Yes, and
  remember this folder** so it doesn't ask again
- A path that doesn't exist logs a warning and falls back to `/config`

### GitHub Copilot Token
- **Default**: empty (log in once with a device code, see [Logging In](#logging-in))
- A fine-grained personal access token with the **Copilot Requests**
  permission, so Copilot works without logging in. Create one at
  [github.com/settings/personal-access-tokens/new](https://github.com/settings/personal-access-tokens/new):
  resource owner your personal account (not an organization), then
  **Account permissions → Copilot Requests**
- Classic tokens (`ghp_…`) are not accepted by Copilot; the log warns about one
- An organization's Copilot Business plan may not allow these tokens. Then use
  the device login instead
- Passed to Copilot as `COPILOT_GITHUB_TOKEN`, so the `gh` CLI keeps its own
  login. It takes precedence over a login made in Copilot
- Masked in the Home Assistant UI and never written to the log, but like every
  add-on option it is stored in the add-on configuration, which is included in
  Home Assistant backups
- With a token set, no login notification is posted

### Approval Mode at Start
- **Default**: `permission_mode: manual`
- How Copilot asks before it runs a command, edits a file or opens a URL,
  when a session starts. Change it during a session with `/permissions`
  (see [Models, Modes and Approvals](#models-modes-and-approvals))
- `manual`: Copilot asks before every command, edit or URL (reading files
  in the working directory needs no approval)
- `assisted`: an AI safety check approves what it judges safe and asks you
  about the rest. It is a convenience, not a security boundary
- `allow-all` (`--allow-all`): no prompts for tools, paths or URLs.
  **⚠️ WARNING**: Copilot then runs commands, edits files and opens URLs as
  root without asking first. That removes the last human checkpoint: a
  misunderstanding, or a prompt injection in any file or web page Copilot
  reads, can change your configuration without asking you. Use only if you
  understand the security implications (see [Security](#security))
- `manual` and `assisted` are written to Copilot's `defaultPermissionMode`
  setting (`~/.copilot/settings.json`) when you change the option, so a mode
  you pick in `/settings` stays until you change the option again.
  `allow-all` is the `--allow-all` flag on every launch. **Continue** and
  **Resume** keep the mode the session had, except with `allow-all`
- Replaces `allow_all` from 3.0.x: `allow_all: true` is now
  `permission_mode: allow-all`. Home Assistant drops the old option when the
  add-on updates, so set the new one again

### Default Model
- **Default**: empty (Copilot's default, usually `auto`)
- The model every session starts with (`--model`), e.g. `gpt-6.1-sol` or
  `mai-code-2`. Type `/model` in Copilot to see the models your plan offers;
  a name that isn't offered still starts the session, but every prompt then
  fails. Anything that can't be a model name is ignored with a warning in the
  log
- Bigger models use far more AI credits: one short prompt to `gpt-6.1-sol`
  cost about 4 credits, against about 0.15 on `auto`. The status line shows
  what the session and your plan have used
- Switch for one session with `/model`, the session picker's **Choose
  model** option, or the **🧠** key on a phone. With this option empty,
  `/config model <name>` in Copilot changes the default it starts with

### Copilot Extra Args
- **Default**: empty
- Extra flags added to every Copilot launch, including those from the session
  picker, e.g. `--autopilot`. Run `copilot --help` in the bash shell for the
  full list
- Parsed like a shell command line, so quoting works: `--agent 'my agent'`
  arrives as one argument

### Update Copilot Automatically
- **Default**: `copilot_auto_update: true`
- Copilot downloads newer versions of itself when it starts, into
  `/data/.cache/copilot`, which is left out of backups. The session picker
  also offers **Update Copilot CLI** (`copilot update`)
- When disabled, Copilot stays on the version in the add-on image
  (`COPILOT_AUTO_UPDATE=false`) and the picker's update option is hidden.
  Add-on updates still bring new versions: the image gets the Copilot version
  that is current when Home Assistant builds it

### tmux Mouse Mode
- **Default**: `false`
- Keep disabled for reliable native browser copy/paste in the ttyd terminal, including login codes
- Enable only if you prefer tmux mouse selection, scrolling, and pane controls

### Your Own tmux Settings
- `~/.tmux.conf` is rewritten from the add-on's options on every start, so edits there don't last. Put your settings in `~/.tmux.local.conf` (`/data/home/.tmux.local.conf`) instead: it's read last, so it wins over the add-on's defaults (including **tmux Mouse Mode**) and survives restarts and updates
- Restart the add-on, or run `tmux source-file ~/.tmux.conf`, to apply a change

### Colours and Diffs
- The terminal shows 24-bit colour (tmux is told that ttyd supports it), so
  Copilot uses its full theme: highlighted prompts, code with a background,
  and red and green diff lines. `/settings theme` picks another palette
  (`default`, `github`, `dim`, `high-contrast`, `colorblind`)
- Each edit shows its diff in the timeline, as in Claude Code. The add-on sets
  Copilot's `timelineExpansion` to `details` when you haven't chosen one.
  **Ctrl+O** switches between collapsed (one line per step, e.g. "Edited 1
  file +2 -1"), groups and details, and Copilot remembers your choice
- Copilot colours the diff text; unlike Claude Code it has no green or red
  background behind the lines and no line numbers

### New Line Key
- The browser terminal can't send Shift+Enter on its own, so the panel types
  Ctrl+J for **Shift+Enter** (and for the phone key bar's **⇧↵**), which
  Copilot reads as a new line in the prompt. In the bash shell Ctrl+J runs the
  line, like Enter

### Files Sidebar
- The **🗂️ Files** button in the header (or the rail on the right edge) opens a sidebar with a tree of `/config`. Hide it with » and drag its left edge to resize it. Click a file to preview it and **Insert path** to type its path at the prompt
- **Recent changes** lists the files in `/config` changed in the last hour, day or week, so you can see what Copilot edited
- **✓ Check HA configuration** runs Home Assistant's configuration check (`ha core check`) before you restart
- **± Changes** lists what changed in `/config` since the last checkpoint, with a coloured diff per file. **↩ Revert file** restores a file (two clicks) and **✓ Accept all changes** saves a new checkpoint. It uses git: if `/config` isn't a repository yet, the tab offers to create a local one (leaving out `secrets.yaml`, `.storage`, databases and logs). Nothing is pushed anywhere
- Files and Recent are read-only. Changes only writes when you click Revert, Accept or Start tracking. Everything is limited to `/config`

### Giving Copilot Files
- Paste (Cmd/Ctrl+V), drag-and-drop onto the terminal, or **📎 Upload** to send images, PDFs, text, YAML, CSV, logs, code or any other file. Several at once work too. Each file is saved to `/data/uploads` and its path is typed at the prompt, ready for your question
- Names are kept, cleaned up for the prompt and given a time stamp, e.g. `/data/uploads/20261020-141233-automations.yaml`. Up to 50 MB per file
- Behind a reverse proxy (NGINX, Caddy, a tunnel), the proxy's own upload limit applies first. NGINX allows only 1 MB unless told otherwise, so set `client_max_body_size 55m;` for Home Assistant if larger uploads fail with "413 Request Entity Too Large"
- Pasting a file copied in Finder or Explorer works in Safari and recent Chrome/Edge; drag-and-drop works in every browser. On an iPhone or iPad, use 📎 to pick from Photos or the Files app, or copy an image (such as a screenshot) and tap 📥 Paste (see [Pasting Into the Terminal](#pasting-into-the-terminal))
- Copilot is started with `--add-dir /data/uploads`, so it can read uploads without asking. If you start `copilot` yourself from a shell, add that flag, or Copilot asks before reading each one
- Uploads are removed after 30 days. Files you want to keep belong in `/config` or `/share`

### Copying Text Out of the Terminal

There are four ways, and which ones you need depends on the device:

- **`🔗 Copy link`** appears in the header on its own whenever a link is on
  screen. One tap copies it, and the status line names the host it took. This
  is the quickest way to get a link out, such as the device login link, on any
  device.
- **`📋 Copy`** opens the terminal's text in a box you can select from. On a
  phone this is the only way to copy arbitrary text: xterm.js has no touch
  support in its selection code and draws to a canvas, so a finger cannot select
  anything in the terminal itself. Long-press in the box for the native selection
  handles, or use **Copy all**. The switch chooses the visible screen or the
  whole scrollback.
- **Mouse selection** copies automatically on a computer. The scissors overlay
  (`✂`) appears only when the clipboard was actually written.
- **A program's own copy command**, if it copies through an OSC 52 escape
  sequence: tmux forwards it (`set-clipboard on`) and the browser writes it to
  the clipboard.

**Long links.** The terminal breaks a long URL across rows, and the add-on puts
it back together — including the case where the tail is re-indented, which would
otherwise leave spaces inside the link. If a link is cut off at the edge of the
screen it is refused rather than copied in half, and the status line says so;
scroll until all of it is visible.

**Plain HTTP.** Over `http://homeassistant.local:8123` browsers do not expose
`navigator.clipboard` at all — that API is restricted to secure contexts. The
add-on falls back to a hidden-textarea copy, which Chrome only permits while it
is handling a user gesture:

- Every **button** works, because your tap is the gesture. So does mouse
  selection, because releasing the button is one.
- **OSC 52 copies do not.** They arrive from the terminal with no tap behind
  them, so the browser refuses them; the add-on says so and points at `📋`.
  Nothing the page can do changes this — it is the browser's security model,
  not a bug.
- Serving Home Assistant over HTTPS makes OSC 52 copies work too.

### Pasting Into the Terminal

On a computer, Cmd/Ctrl+V works as usual. A phone or tablet has no paste key,
and a long-press on the terminal shows no Paste menu, so use **`📥 Paste`** in
the header (it works on a computer too):

- Over **HTTPS**, it pastes what's on the clipboard straight away. A copied
  **image** is uploaded like one sent with 📎, and its path is typed at the
  prompt.
- Over **plain HTTP** (browsers don't let a page read the clipboard there), and
  in the cases below, a box opens instead. Long-press or right-click in it, choose **Paste**, then
  **Insert in Terminal**. An image pasted into the box is uploaded too.
- **iPhone and iPad:** iOS asks before an app reads what another app copied.
  With its default setting (**Ask**) the first tap is refused, and the box
  opens: tap **Paste from Clipboard**, then iOS's **Paste** bubble. To paste in
  one tap, open iOS **Settings → Apps → Home Assistant** (or **Safari**, if you
  use HA in Safari) and set **Paste from Other Apps** to **Allow**. iOS then
  shows a short "pasted from …" notice each time.
- **Home Assistant app on a Mac:** Cmd+V doesn't paste anywhere in the app,
  and it refuses page clipboard reads. Tap **📥**, then right-click in the box,
  choose **Paste** and **Insert in Terminal**. (In Safari or Chrome on a Mac,
  Cmd+V works as usual.)

This is the easiest way to paste text, such as a prompt or a token, on a
phone. Line breaks are kept, and control characters are removed, as for
copying.

**Screenshots without saving them.** On an iPhone or iPad, take a screenshot,
tap its thumbnail, then the **✓** at the top right and **Copy and Delete** (or
share it and choose **Copy**). Back in the panel, tap **📥**: the screenshot is uploaded and its
path typed at the prompt, ready for your question, and nothing is saved to
Photos. On a Mac, **Ctrl+Shift+Cmd+4** puts a screenshot on the clipboard;
paste it with Cmd+V or 📥.

### Scrolling on a Phone or Touch Screen

Swipe up and down over the terminal. A mouse wheel has always worked, but touch
did not: xterm.js ignores touch entirely while the program in the terminal has
taken over the mouse. Swipes are now translated into wheel events, so they
behave the same as a wheel.

Pinch-zoom and horizontal panning still belong to the browser, and putting a
second finger down stops the scroll — so a pinch is not read as a drag.

### Keys for a Phone or Tablet

On a touch screen, a row of keys sits above the on-screen keyboard, for the
keys a terminal program needs that the keyboard doesn't have:

| Key | What it sends |
|-----|---------------|
| **Esc** | Escape: stops what Copilot is doing, or closes a menu |
| **↑ / ↓** | Arrow keys: move through menu options and earlier prompts |
| **Tab** | Tab: completes a file name or command |
| **⇧Tab** | Shift+Tab: switches Copilot's mode (Interactive, Plan, Autopilot) |
| **🧠** | Types `/model`: press **↵** to open the model list. It doesn't press Enter itself, so a half-typed prompt is never sent |
| **^C** | Ctrl+C: clears what you've typed, or cancels. Two in a row would quit Copilot, so after one tap the key shows *wait* for two seconds and ignores taps. To quit Copilot, type `/exit` |
| **⇧↵** | Ctrl+J: a new line in Copilot's prompt, as for Shift+Enter (see [New Line Key](#new-line-key)) |
| **↵** | Enter |

Tapping a key leaves the on-screen keyboard open. The row only appears when a
touch screen is the main pointer, so a laptop with a touch screen, or an iPad
with a trackpad, doesn't show it.

### Reading the Clipboard

**Reading** the clipboard *from* the terminal is deliberately not implemented:
OSC 52 read requests (`\e]52;c;?\a`) are swallowed rather than answered, so a
program in the terminal cannot exfiltrate your clipboard.

### Persistent Packages
- Configure APK and pip packages to auto-install on startup
  (`persistent_apk_packages`, `persistent_pip_packages`)
- Packages are stored in `/data/packages` and survive restarts
- Install more at any time with `persist-install` (see
  [PERSISTENT_PACKAGES.md](PERSISTENT_PACKAGES.md))

### Home Assistant Plugin
- **Default**: `home_assistant_plugin: true`
- Installs [homeassistant-config](https://github.com/ESJavadex/claude-homeassistant-plugins), a plugin bundled in the image, into Copilot. It was written for Claude Code; Copilot CLI installs Claude Code plugins and runs their skills and hooks. It gives Copilot:
  - The Home Assistant syntax of 2026 (automations, scripts, template entities, blueprints, dashboards), through the `homeassistant-config` skill, which Copilot uses by itself when it works on your configuration
  - Three skills to ask for, e.g. "run the ha-check skill" or "check my configuration":
    - `ha-check`: check the whole configuration (syntax with `!include`/`!secret`, removed and deprecated syntax, dashboards, missing includes, undefined secrets, `ha core check`)
    - `ha-upgrade`: find outdated syntax and migrate it, with backups, after you approve the plan
    - `ha-find-duplicates`: duplicate and near-duplicate automations and scripts
  - A check of every YAML file Copilot writes or edits
- The check after each edit only blocks a broken file (YAML syntax, tabs, duplicate keys): Copilot sees "Tool result blocked: … is broken … Fix the file before continuing." and fixes it. Outdated syntax comes back to Copilot as advice, compared with the Home Assistant version you run; if `ha core check` or Repairs disagree, they win
- Files your configuration never loads (archive or draft folders) are skipped by the checks
- Installed on the first start without network access, with `copilot plugin marketplace add` and `copilot plugin install homeassistant-config@claude-homeassistant-plugins`. Copilot loads it from the image (`/opt/claude-plugins`), so add-on updates bring newer plugin versions
- The image pins a release of the [herszcik fork](https://github.com/herszcik/claude-homeassistant-plugins) of the plugin (`v2.1.4-copilot.1`), which adds a fix so the check also sees edits Copilot makes with `apply_patch`. The fix has been sent upstream as [ESJavadex/claude-homeassistant-plugins#12](https://github.com/ESJavadex/claude-homeassistant-plugins/pull/12)
- Turning the option off disables the plugin, and turning it on again enables it. You can also disable or remove it inside Copilot with `/plugin`: the add-on only acts when the option changes, so it keeps your choice across restarts and updates

### Init Commands
- **Default**: `init_commands: []`
- Shell commands run once on every start, as root, after persistent packages are installed and before the terminal starts. Each runs in `/config`, and its output appears in the add-on log
- Each command gets 120 seconds. A command that never ends is stopped so the panel can start, so start services in the background and send their output to your own log:

```yaml
init_commands:
  - nohup /config/my-bridge/start-bridge.sh > /config/my-bridge/bridge.log 2>&1 &
  - git config --global user.name "Home Assistant"
```

- A failing command is logged as a warning and the add-on carries on
- Only the add-on configuration is used. Scripts in `/config` are never run automatically, because other add-ons can write there

**Example Configuration**:
```yaml
auto_launch: false
tmux_mouse: false
permission_mode: assisted
copilot_model: ""
copilot_extra_args: "--autopilot"
copilot_auto_update: true
persistent_apk_packages:
  - ripgrep
  - git
persistent_pip_packages:
  - requests
```

Your login is stored in the add-on's own `/data` (`/data/home/.copilot`), outside `/config`, and persists across add-on updates and restarts, so you won't need to log in again.

## Usage

### Voice Input

Open **Voice Input** to dictate text, review and edit it, then **Copy Text**
or **Insert in Terminal**. Insertion never presses Enter, and strips control
characters and line breaks so a transcript cannot submit a shell command.

For Firefox, or a Companion app WebView without browser speech recognition,
configure a Home Assistant speech-to-text engine (for example Whisper) and set:

```yaml
voice_stt_provider: stt.faster_whisper
voice_language: de
```

Use your actual STT entity ID from **Settings → Devices & services → Entities**
(filter by the speech-to-text domain), and a language supported by that engine.
Legacy STT provider names are also accepted. An empty `voice_language` uses
your browser language; you can change the language in the dialog. The add-on
matches regional codes such as `de-DE` to `de` if the engine supports it.
It does not automatically choose or run an Assist conversation pipeline.

Microphone access requires **HTTPS** (or localhost) and browser/app permission.
In the Companion app, check both the app's OS microphone permission and the
WebView's permission prompt. Availability still depends on the app/WebView.
The add-on cannot enable microphone access that the browser or app blocks.

Each recording is limited to 60 seconds and kept in memory. Audio goes through
the Supervisor to the configured HA STT engine; neither audio nor transcripts
are written to add-on storage or logs. A cloud STT engine may send audio to its
own service under your HA configuration; choose a local engine to keep it local.
The Supervisor token is never sent to the browser. Close the dialog to cancel.

With `voice_stt_provider` empty, browsers supporting the Web Speech API use
their own speech service, which may be online. Firefox needs the HA option.
An invalid or unavailable configured HA provider never silently falls back to
the browser's speech service.
If transcription fails, check the configured entity and language, that its
engine supports 16 kHz mono PCM audio, and that Home Assistant is reachable.

Copilot launches automatically when you open the terminal. You can also start
it yourself from a shell with `copilot` (add `--add-dir /data/uploads` to let
it read uploads without asking).

### Home Assistant Status Line

A status bar under Copilot's prompt for the session and the home. The default
is two short lines that fit a phone. Each piece hides itself when there's
nothing to say, so on a quiet day it looks like this:

```text
GPT-6 Luna │ ctx 63% │ config (main*) │ AIC 0.42
🏠 ✓
```

When something needs a look, the home line says what:

```text
🏠 🚨 Kitchen smoke │ 🤖 3 broken │ 💾 9d │ ⬆ HA 2026.11.0 │ 🔋 Door sensor
```

To try it in a shell: `ha-statusline --preview`.

The add-on sets it as `statusLine` in `~/.copilot/settings.json`, together
with `footer.showCustom`, which Copilot needs to draw it, and
`footer.showQuota`, which adds your plan's credits for the month to Copilot's
own footer line above the prompt, as VS Code shows them:

```text
/config [⎇ main*]      Plan: 8,980/20,000 (44% used) · Session: 0.08 AIC used
```

A `false` you set for either is kept. The plan line isn't shown with custom
model providers, and the reset date isn't shown (plans reset on the 1st of the
month). Copilot's own `/statusline` command chooses which of its built-in items
the footer shows.

**Pieces.** The `statusline` option is a list of pieces, in display order.
Leave it empty for the layout above, which is `model context folder usage`,
a new line, then `alerts repairs automations backup disk core updates battery`.

| Piece | Shows | When |
| --- | --- | --- |
| `model` | Model name | Always |
| `context` | `ctx`: share of the context window left (green → orange → yellow → red) | Always |
| `folder` | Folder and git branch, `*` with uncommitted changes | In a folder |
| `duration` | Session time | After a minute |
| `lines` | Lines added and removed | Once Copilot edits |
| `usage` | AI credits this session has used, e.g. `AIC 0.15`. Older Copilot versions report premium requests instead, e.g. `PR 3` | After the first reply |
| `tokens` | Input and output tokens of the session | After the first reply |
| `alerts` | Smoke, gas, carbon monoxide, water and safety sensors that are on, in red | When one is on |
| `repairs` | Supervisor issues, by name when there is one (`ha resolution info` shows them); red if the system is unhealthy. A missing full backup is left to `backup` | When there are any |
| `automations` | Automations that failed to load | When there are any |
| `backup` | Age of the latest backup | Over 2 days (yellow), over 7 (red) |
| `disk` | Disk use | From 80% |
| `core` | A new Home Assistant version | When there is one |
| `updates` | Pending updates (core, OS, add-ons, HACS) | When there are any |
| `unavailable` | Unavailable entities. Not in the default: devices that are off often count too | When there are any |
| `battery` | Batteries under 20%. One that hasn't reported for a day is skipped, since its level is old | When there are any |
| `people` | People home | Not in the default |
| `weather` | The first weather entity, e.g. ☀ 18°C | Not in the default |
| `sensor.x` or `Label=sensor.x` | Any entity's state | Always |
| `---` | New line | |
| `-sensor.x` or `-sensor.car_*` | Leaves matching entities out of the home pieces (`*` matches anything) | |
| `off` | Turns the status line off | |

For example, one line with the essentials and your CO₂ sensor:

```yaml
statusline:
  - model
  - context
  - usage
  - "---"
  - alerts
  - backup
  - people
  - CO₂=sensor.living_room_co2
```

**Leave things out.** A coffee machine that is only on when in use, or a car
that stops reporting its battery once parked, shows up in `unavailable` or
`battery` without anything being wrong. Add a line starting with `-` for each:

```yaml
statusline:
  - unavailable
  - battery
  - -switch.coffee_machine
  - -sensor.car_*
  - -media_player.*
```

With only `-` lines, the default layout is kept and they apply to it. They
don't hide an entity you add as a piece. For a precise "offline" count, make a
template sensor with your own rules and add it as a piece, e.g.
`Offline=sensor.offline_devices`.

**On a phone.** The bar is the same on every device: the panel is one terminal
session, shared by every browser that opens it. For a narrow screen, keep a
short list, like `model context usage --- alerts backup battery`.

Every piece works on every install: backups, disk, versions and repairs come
from the Supervisor, which the add-on always has.

**Make your own status line.** Point `statusLine.command` in
`~/.copilot/settings.json` at your own script. The add-on never replaces a
status line you made: it only sets up its own when there is none, and `off`
only removes its own. `ha-statusline --home` prints the home pieces on one line
for your script. `ha-statusline --refresh` fetches the data now and prints any
error, and `ha-statusline --segments` lists the piece names.

Home Assistant is never queried while the line is drawn. A background refresh
reads the states every 30 seconds, and the backups, disk and repairs every 5
minutes, into `/tmp/ha-statusline`, so it stays light on a Raspberry Pi. Entity
names and states have control characters removed before they reach the
terminal, and the Supervisor token is only ever sent to the Supervisor. The
style is based on [susomejias/claude-statusline](https://github.com/susomejias/claude-statusline).

### Models, Modes and Approvals

Three separate switches change how Copilot works, each at any time in a
session:

- **Model**: `/model` lists the models your plan offers, with the AI credits
  each uses per million tokens, and switches for the current session. The
  session picker's **Choose model** option and the phone's **🧠** key open
  the same list. **Default Model** (or, with it empty, `/config model
  <name>`) sets the one sessions start with
- **Mode**: **Shift+Tab** (**⇧Tab** on a phone) cycles Interactive, Plan
  (Copilot writes a plan for you to approve before it changes anything) and
  Autopilot (it carries on without waiting for you between steps). The
  footer shows the current mode
- **Approvals**: `/permissions manual`, `/permissions assisted` or
  `/permissions allow-all` changes whether Copilot asks before it acts.
  **Approval Mode at Start** sets the one sessions start with

Claude Code's Shift+Tab also switched its permission mode. Copilot's
Shift+Tab can't be remapped, so approvals use `/permissions` instead.

### Session Picker

The session picker is the menu for starting Copilot and the tools around it.

- **`auto_launch: true`** (the default): Copilot starts as soon as you open
  the terminal, and the picker appears when you exit it (`/exit`, Ctrl+D, or
  Ctrl+C twice).
- **`auto_launch: false`**: the picker is the first thing you see.

Whatever you start from the picker, you come back to it when that ends.

```text
GitHub Copilot CLI version: 1.0.121

Choose your Copilot session type:

  1) 🆕 New interactive session (default)
  2) ⏩ Continue most recent session (--continue)
  3) 📋 Resume from session list (--resume)
  4) 🔧 Custom Copilot command (manual flags)
  5) 🔐 Copilot login (device code)
  6) 🐙 GitHub CLI login (gh auth)
  7) 🧠 Choose a model, then start a session (/model)
  8) 🔄 Update Copilot CLI (copilot update)
  9) 🐚 Drop to bash shell
 10) ❌ Exit
```

| Option | What it does |
| --- | --- |
| 1 New interactive session | Starts `copilot` in a new session. Pressing Enter on its own picks this. |
| 2 Continue most recent session | `copilot --continue`: reopens the most recent session with its full context |
| 3 Resume from session list | `copilot --resume`: lists earlier sessions to pick from |
| 4 Custom Copilot command | Asks for your own arguments, e.g. `--model <name>` or `-p "summarise automations.yaml"` for a one-off answer. Empty input starts a new session. |
| 5 Copilot login | `copilot login --device-code`: shows a code to enter at github.com/login/device, also posted as a Home Assistant notification (see [Logging In](#logging-in)) |
| 6 GitHub CLI login | `gh auth login` by browser or personal access token, so Copilot can use `gh` for issues and pull requests. The login is kept in `/data`. |
| 7 Choose a model | `copilot -i /model`: starts a new session with the model list open. Pick one with the arrows and Enter, then type your prompt. The choice is for that session only. |
| 8 Update Copilot CLI | `copilot update`: downloads the latest Copilot into `/data/.cache/copilot`. Only shown with `copilot_auto_update: true`; without it, the options below move up one number. |
| 9 Drop to bash shell | A plain shell in the working directory, for `ha`, `git`, `persist-install` and so on. `exit` returns to the menu. |
| 10 Exit | Closes the picker and ends the terminal session. Reload the panel to start a new one. |

Options 1 to 4 and 7 add the flags from your configuration: `--add-dir
/data/uploads`, `--allow-all` with `permission_mode: allow-all`, `--model` from
`copilot_model`, and `copilot_extra_args`. Option 4 shows them before it runs.

On a narrow screen, such as a phone, the picker shows a shorter version of
the same menu.

The terminal runs in a tmux session that outlives the browser tab. Closing the
tab, or opening the panel on another device, reattaches to the same running
session. You don't need option 2 for that.

For the `gh` token login, the picker suggests the `repo`, `read:org` and
`workflow` scopes. A fine-grained token limited to the repositories you want
Copilot to work on is safer.

### Running More Than One Copilot

The terminal's tmux session can hold several windows, each with its own
Copilot or shell, for example a second Copilot while the first is busy running
a long command, or a shell beside a Copilot whose command you don't want to
interrupt. They all keep running when you switch away or close the panel.

**Every device shows the same windows.** The panel on each phone, tablet and
computer attaches to the same tmux session, so a window opened on one device
appears on the others, and switching windows on one device switches the
others too. That is what lets you start something on one device and carry on
from another. It also means two devices can't show different windows at the
same time.

**tmux keys**, for a keyboard (the phone key bar has no `Ctrl-b`):

| Keys | What it does |
| --- | --- |
| `Ctrl-b c` | New shell window. Run `pwd` to check its working directory and `copilot-session-picker` to open the menu |
| `Ctrl-b 1` … `9` | Go to that window |
| `Ctrl-b n` / `Ctrl-b p` | Next / previous window |
| `Ctrl-b w` | List all windows with what each is running; pick one with the arrows and Enter |
| `Ctrl-b ,` | Rename the window (shown in the status bar) |
| `Ctrl-b &` | Close the window, after asking |

- The status bar at the bottom starts with the session name, `[copilot]`, and
  lists the windows: `*` marks the current one and `-` the one before. A
  window running Copilot from the session picker (including the first one) is
  listed as `bash`, because tmux names a window after the shell that started
  it; rename it with `Ctrl-b ,`
- Use lower case: `Ctrl-b C` (capital, for example with Caps Lock on) opens
  tmux's options screen instead. Press `q` to leave it
- Avoid `Ctrl-b d` (detach): the panel shows a disconnected terminal until it
  reconnects
- `tmux new-window copilot-session-picker` opens a window that closes when you
  exit the picker, with no shell to exit afterwards
- With **tmux Mouse Mode** on, clicking a window name in the status bar
  switches too

Each Copilot uses roughly 0.5 GB of memory, which matters on a 2–4 GB Pi or
HA Green. Two Copilots share `/config`, so they can overwrite each other's
changes, and one can restart Home Assistant under the other. They also share
your plan's AI credits.

### Logging In

Copilot's browser login doesn't work in the add-on: it waits for a callback
on the container's own localhost, which your browser can't reach. Log in with
a device code instead, in one of these ways:

- **Session picker option 5**, **Copilot login (device code)**, which runs
  `copilot login --device-code`
- **Inside Copilot**: type `/login`, choose **GitHub.com**, then **Sign in
  with a device code** (not the recommended browser option)
- **Set [GitHub Copilot Token](#github-copilot-token)** in the configuration
  and skip the login altogether

Copilot then prints "visit https://github.com/login/device and enter code
XXXX-XXXX". Open the link on any device, sign in to GitHub and enter the code.
Copilot carries on by itself once you approve it.

The add-on also posts the link and the code as a **"GitHub Copilot login"**
Home Assistant notification, including in the Companion app, so you don't need
to read them off the terminal. This also happens when you run `/login` again to
switch account. The notification disappears by itself once the login is saved,
or after 15 minutes when the code expires, and a stale one left over from
before a restart is cleared on startup. The add-on reads the window currently
shown in the terminal, so log in in that window. The notification ID includes
the container's hostname, so two installed copies of the add-on don't clear
each other's notification. The **`🔗 Copy link`** button in the header copies
the device link too.

Notifications are visible to every Home Assistant user, not only admins.
Whoever enters a code logs their own GitHub account in to this terminal, and
only while the code is valid. No notification is posted when
`copilot_github_token` is set.

The login is kept in `/data/home/.copilot` and survives restarts and updates.

### What the Add-on Sets Up for Copilot

- **Start-up flags**: the working directory, `--add-dir /data/uploads` (for
  files you paste, drop or upload), `--allow-all` with **Approval Mode at
  Start** set to `allow-all`, `--model` from **Default Model**, and **Copilot
  Extra Args**
- **Approval mode** for new sessions, `manual` or `assisted`, in
  `~/.copilot/settings.json` (`defaultPermissionMode`)
- **Personal instructions** in `~/.copilot/copilot-instructions.md`: install
  packages with `persist-install`, back up a file before changing it (see
  [Undoing Copilot's Changes](#undoing-copilots-changes)), check the
  configuration with `ha core check`, and how to reach the Home Assistant APIs
  with `$SUPERVISOR_TOKEN`. The add-on refreshes this file on every start while its
  first line is the add-on's marker comment. Delete that line to make the file
  yours: it is never changed again
- **A personal skill**, `persistent-package-manager` in
  `~/.copilot/skills`, so Copilot uses `persist-install` whenever you ask it to
  install something. It is only copied when it's missing, so your changes to
  it are kept
- **The Home Assistant plugin** (see [Home Assistant Plugin](#home-assistant-plugin))
  and the [status line](#home-assistant-status-line)
- In `/config`, Copilot also reads a `CLAUDE.md`, `AGENTS.md` or
  `.github/copilot-instructions.md` if you have one

Copilot keeps its login, settings and sessions in `/data/home/.copilot`
(`config.json` holds the login and trusted folders, `settings.json` your
settings). Its logs in `/data/home/.copilot/logs` and downloaded versions in
`/data/.cache/copilot` are left out of backups.

### Undoing Copilot's Changes

Three ways, from the quickest to the widest:

- **`/undo` (or `/rewind`) in Copilot** rolls the session back to an earlier
  prompt. Choose **Conversation + files** to also restore the files Copilot
  changed since then (files you changed yourself meanwhile are skipped)
- **Backups in `/config/.copilot-backups/<date>/`**: Copilot's instructions
  tell it to copy an existing file there, under its path in `/config`, before
  its first change to it that day, and to say what it backed up. Copy a file
  back to restore it. Databases, logs, `.storage/` and very large files are
  not copied. The add-on deletes day folders older than 30 days on start. In
  a git repository you already had, add `.copilot-backups/` to its
  `.gitignore` so the Changes tab doesn't list them
- **The Changes tab** in the Files sidebar shows every change in `/config`
  since the last checkpoint, with **Revert file** for each

### Running Next to Claude Terminal Pro

This add-on can be installed alongside the original
[Claude Terminal Pro](https://github.com/ESJavadex/claude-code-ha). It has its
own slug, so each has its own `/data` (logins, history, settings, packages),
container, terminal session, sidebar entry (**Copilot Terminal** here) and
login notification. Both ports are closed by default; if you publish them in
both, give each different host ports.

What they share:

- **`/config`**: two assistants working at the same time can overwrite each
  other's edits, or restart Home Assistant under each other
- **The Changes tab**: both use the same git repository in `/config`, so
  **Accept all changes** in one also accepts changes made through the other
- **Memory**: each running Copilot or Claude needs roughly 0.5 GB of RAM

Stop the one you're not using if memory is tight.

### Common Commands

- `copilot` - Start an interactive Copilot session
- `copilot -p "your prompt"` - Ask Copilot a single question and exit
- `copilot --continue` - Continue the most recent session
- `copilot --resume` - Pick an earlier session to resume
- `copilot --help` - See all available options
- `copilot login --device-code` - Log in with a device code
- `copilot update` - Update Copilot (with `copilot_auto_update` on)
- `copilot plugin list` - List installed plugins, such as the Home Assistant plugin
- `ha core check` - Check the Home Assistant configuration (`ha --help` for more)
- `gh` - The GitHub CLI, e.g. `gh auth status`
- `persist-install` - Install packages that survive restarts

The terminal starts directly in your `/config` directory, giving you immediate access to all your Home Assistant configuration files. This makes it easy to get help with your configuration, create automations, and troubleshoot issues.

These folders are also mounted, read/write:

- `/addons`: local add-ons, for developing your own
- `/share`: the folder shared between add-ons and Home Assistant
- `/media`: the media folder

`/backup`, `/ssl` and `/addon_configs` are not mounted. Anyone who can open
this terminal can read and change everything it mounts (see
[Security](#security)). Those folders hold every backup, your TLS private keys
and other add-ons' state, such as Z-Wave network keys and Matter credentials.
Use Studio Code Server or the Samba share if you need them.

## Features

### Core Features
- **Web Terminal**: Access a full terminal environment via your browser
- **Auto-Launching**: Copilot starts automatically when you open the terminal
- **GitHub Copilot CLI**: Copilot's agent for programming, troubleshooting and more, with the models your plan offers
- **Direct Config Access**: Terminal starts in `/config` for immediate access to all Home Assistant files
- **Simple Setup**: Log in with a device code, or use a token
- **Home Assistant Integration**: Access directly from your dashboard

### Enhanced Features (Pro)
- **Persistent Packages**: Install system (APK) and Python (pip) packages that survive restarts
- **Auto-Install Configuration**: Set packages to auto-install on startup
- **Simple Management**: Use `persist-install` command for easy package installation
- **Python Virtual Environment**: Isolated Python environment in `/data/packages`

## Troubleshooting

- **Copilot doesn't start**: choose the bash shell in the session picker and run `copilot --version`. The add-on log starts with a health check that says whether Copilot runs and whether github.com, ghcr.io and api.githubcopilot.com can be reached
- **The browser login hangs**: use the device code instead (see [Logging In](#logging-in))
- **Authentication fails with a token**: check that it is a fine-grained token owned by your own account (not an organization) with the **Copilot Requests** permission. Your organization's policy may block Copilot CLI or these tokens (Copilot Business can); then use the device login instead
- **"Model replaced by auto because of an administrator-managed setting"**: your Copilot plan or organization decides which models you can use. `/model` lists them
- If you see permission errors, try restarting the add-on
- Check the add-on logs for any error messages

### Typing Lags or Pauses for a Few Seconds, Then Catches Up

This has been traced to Home Assistant's own ingress layer (not this add-on):
requests to the terminal panel are proxied through Home Assistant's ingress
reverse proxy and appear to pass through the frontend's service worker
(Workbox), which can occasionally add several seconds of latency without
dropping the underlying WebSocket connection - the input just queues and then
flushes all at once.

Both ports are closed by default. To try bypassing ingress, open the add-on's
**Configuration** tab, set a host port under **Network** for 7680 (this add-on's
own web UI, still proxied to ttyd, with image paste) or 7681 (ttyd directly),
then restart the add-on and open `http://<home-assistant-host>:<port>/`. If
the lag disappears, it confirms the ingress layer rather than anything in this
add-on. **Read [Security](#security) first**: neither port has a login.

## Security

**This add-on gives Copilot a lot of power by design**: it runs as root in its
container, has read/write access to `/config`, `/addons`, `/share` and
`/media`, and can call the Supervisor and Home Assistant APIs.

**Any Home Assistant user can reach the terminal, not just administrators.**
`panel_admin: true` hides the sidebar entry from non-admins, but it does not
restrict the ingress URL behind it. That is how ingress works in Home Assistant
generally, not something this add-on can switch off: any signed-in user can get
an ingress session and the add-on's ingress URL (see
[core#60120](https://github.com/home-assistant/core/pull/60120)). Here that
means a non-admin account is one URL away from a root shell that can write
anywhere in those folders and drive the Supervisor API. Treat every account on
your instance as trusted while this add-on is installed.

**`permission_mode: allow-all` removes the last human check.** Copilot then runs commands,
edits files and opens URLs without asking. A misunderstanding, or a prompt
injection in any file or web page Copilot reads, can change your configuration
before you see it.

**Publishing port 7680 or 7681 exposes an unauthenticated root shell.** Both
ports are closed by default and ingress needs neither. If you map one to your
host, anyone who can reach that port on your network gets the same shell with
no Home Assistant account involved at all. Leave them unset unless the port is
firewalled off and you accept that. While a port is unpublished, the add-on
also refuses connections to it from other add-ons on Home Assistant's internal
network. There is no other way in: the session is not shared with any remote
service.

## Credits

**Original Creator:** Tom Cassady ([@heytcass](https://github.com/heytcass)), [home-assistant-addons](https://github.com/heytcass/home-assistant-addons)
**Claude Terminal Pro:** Javier Santos ([@esjavadex](https://github.com/esjavadex)), [claude-code-ha](https://github.com/ESJavadex/claude-code-ha)
**Copilot Terminal Pro:** [@herszcik](https://github.com/herszcik), [copilot-terminal-pro](https://github.com/herszcik/copilot-terminal-pro)

GitHub Copilot is a trademark of GitHub, Inc. This add-on is not affiliated with or endorsed by GitHub.
