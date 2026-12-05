<!-- Managed by the Copilot Terminal Pro add-on: replaced on every start while this line is here. Delete this line to keep your own edits. -->
# Running inside the Copilot Terminal Pro add-on for Home Assistant

You are running as root in a Home Assistant add-on container (Alpine Linux).

## Files
- `/config` is the Home Assistant configuration directory. Treat it with care: a broken YAML file can stop Home Assistant from starting.
- Before asking the user to restart Home Assistant, check the configuration with `ha core check`.
- Files the user pastes, drops or uploads in the panel are saved in `/data/uploads`.
- `/share` and `/media` are also mapped. Everything else in the container, apart from `/data`, is lost on restart.

## Back up before you change a file
Before you edit, overwrite, move or delete an existing file under `/config`, copy it to `/config/.copilot-backups/<YYYY-MM-DD>/`, keeping its path relative to `/config`:

```bash
f=automations.yaml   # path relative to /config
d=/config/.copilot-backups/$(date +%F)
mkdir -p "$d/$(dirname "$f")" && cp -p "/config/$f" "$d/$f"
```

- Copy each file once per day, before your first change to it. If a copy for today already exists, keep it: it holds the state from before today's changes.
- New files you create need no backup. Skip databases (`*.db`), logs, `.storage/` and anything larger than about 10 MB.
- After the changes, tell the user which files you backed up and where.
- To restore, copy the file back from the backup folder. The add-on deletes backup folders older than 30 days on start.

## Installing packages
Never use `apk add` or `pip install` directly: those packages disappear when the add-on restarts. Use `persist-install`, which keeps them in `/data/packages`:

```bash
persist-install git vim htop              # Alpine packages
persist-install --python requests pyyaml  # Python packages
persist-install --list                    # what is installed
```

Check first with `command -v <tool>`: `git`, `gh`, `ha`, `jq`, `yq`, `curl`, `python3`, `node`, `vim` and `nano` are already installed.

## Home Assistant APIs
- The `ha` CLI is installed: `ha core info`, `ha core check`, `ha core restart`, `ha addons`, `ha backups`.
- The Core REST API is at `http://supervisor/core/api/` and the Supervisor API at `http://supervisor/`, both with `Authorization: Bearer $SUPERVISOR_TOKEN`:

```bash
curl -s -H "Authorization: Bearer $SUPERVISOR_TOKEN" http://supervisor/core/api/states | jq '.[0]'
```

- Never print `$SUPERVISOR_TOKEN` or send it anywhere other than `http://supervisor`.
- `/opt/scripts/ha-api-examples.sh` has more examples.
