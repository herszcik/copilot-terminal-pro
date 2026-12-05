# Image and File Paste

## Overview

Copilot Terminal Pro lets you paste, drop or upload images and other files straight into the web interface. Each file is saved in the add-on and its path is typed at Copilot's prompt, ready for your question: describe a screenshot, read the text in a photo, explain a log or fix a YAML file.

## How It Works

The add-on includes a lightweight Node.js service that:
- Runs on port 7680 (the main web interface, reached through ingress)
- Embeds the ttyd terminal, which listens on port 7681 inside the container
- Handles uploads via paste, drag-drop, the **📎 Upload** button or **📥 Paste**
- Saves files to `/data/uploads/`
- Types the saved path at the prompt

Copilot is started with `--add-dir /data/uploads`, so it can read uploads without asking first.

## Usage Methods

### Method 1: Paste (Keyboard)
1. Copy an image or a file to your clipboard (a screenshot, an image in a browser, a file in Finder or Explorer)
2. Click in the terminal
3. Press **Ctrl+V** (or **Cmd+V** on a Mac)
4. The file uploads and its path is typed at the prompt
5. Type your question after the path and press Enter

Pasting a file copied in Finder or Explorer works in Safari and recent Chrome/Edge.

### Method 2: Drag and Drop
1. Drag one or more files from your file manager
2. Drop them anywhere on the terminal
3. Each file uploads and its path is typed at the prompt

### Method 3: Upload Button
1. Click **📎 Upload** in the header
2. Pick one or more files (on an iPhone or iPad, from Photos or the Files app)
3. Each file uploads and its path is typed at the prompt

### Method 4: Paste Button (Phones and Tablets)
1. Copy an image, for example a screenshot: tap its thumbnail, then **✓ → Copy and Delete**
2. Tap **📥 Paste** in the header
3. The image uploads and its path is typed at the prompt

Over plain HTTP, or when the browser refuses to read the clipboard, a box opens instead: paste into it, then **Insert in Terminal**. See [Pasting Into the Terminal](DOCS.md#pasting-into-the-terminal).

## File Storage

- **Location**: `/data/uploads/`
- **Naming**: the original name, cleaned up so it needs no quoting at the prompt and given a time stamp, e.g. `/data/uploads/20261020-141233-automations.yaml`. A clipboard image with no name becomes e.g. `20261020-141233-pasted.png`
- **Formats**: any file type: images, PDFs, text, YAML, CSV, logs, code
- **Size limit**: 50 MB per file
- **Clean-up**: files older than 30 days are removed when the add-on starts. Files you want to keep belong in `/config` or `/share`

## Examples

### Describe an image
```text
/data/uploads/20261020-141233-pasted.png what does this dashboard card show?
```

### Read the text in a screenshot
```text
/data/uploads/20261020-141233-pasted.png extract the error message
```

### Work on a file
```text
/data/uploads/20261020-141233-automations.yaml compare this with my automations.yaml
```

## Architecture

```
┌─────────────────────────────────────────┐
│   Home Assistant Ingress (Port 7680)    │
│                                         │
│  ┌───────────────────────────────────┐  │
│  │  Upload Service (Node.js)         │  │
│  │  - Serves the web interface       │  │
│  │  - Handles uploads via /upload    │  │
│  │  - Saves to /data/uploads         │  │
│  └───────────────────────────────────┘  │
│                                         │
│  ┌───────────────────────────────────┐  │
│  │  ttyd Terminal (Port 7681)        │  │
│  │  - Embedded in an iframe          │  │
│  │  - tmux session with Copilot CLI  │  │
│  └───────────────────────────────────┘  │
└─────────────────────────────────────────┘
```

## Technical Details

### Dependencies
- **Express**: lightweight HTTP server
- **Multer**: handles multipart/form-data for uploads
- **http-proxy-middleware**: proxies the terminal and its WebSocket
- All are pure JavaScript and work on a Raspberry Pi

### Resource Usage
- **Memory**: a few tens of MB for the Node.js service
- **CPU**: minimal (only active during uploads)
- **Disk**: uploads in `/data/uploads/`, removed after 30 days

### Ports
- **7680**: upload service and web interface (ingress)
- **7681**: ttyd terminal (embedded; listens only inside the container unless you publish the port)

### Security
- Files are only stored, never run
- 50 MB limit per file
- Names are cleaned up, so a file name can't add anything to the command line
- Only Home Assistant's ingress proxy can reach the service, unless you publish port 7680 (see [Security](DOCS.md#security))

## Troubleshooting

### File not uploading
1. Check the browser console for errors (F12)
2. Ensure the file is under 50 MB
3. Behind a reverse proxy (NGINX, Caddy, a tunnel), the proxy's own upload limit applies first. NGINX allows only 1 MB unless told otherwise: set `client_max_body_size 55m;`
4. Check the add-on's **Log** tab: lines from the service start with `[Image Service]`

### Can't find an uploaded file
1. List uploads: `ls -la /data/uploads/`
2. Remember files older than 30 days are removed on start
3. Check disk space: `df -h /data`

### Paste not working
1. Click in the terminal first, so the page has focus
2. Over plain HTTP, browsers don't let a page read the clipboard: use **📥 Paste**, drag-drop or **📎 Upload** instead
3. On an iPhone or iPad, set **Paste from Other Apps** to **Allow** for the Home Assistant app (or Safari) to paste in one tap

## Browser Compatibility

✅ **Supported**:
- Chrome/Edge 90+
- Firefox 90+
- Safari 14+
- The Home Assistant Companion app

⚠️ **Limited Support**:
- Pasting files copied in a file manager needs Safari or recent Chrome/Edge
- Without clipboard access, use drag-drop, **📎 Upload** or **📥 Paste**

## Privacy & Storage

- Files are stored locally on your Home Assistant system
- A file is only sent to GitHub Copilot when Copilot reads it to answer you
- You can delete uploads yourself: `rm /data/uploads/*`
- Uploads survive add-on restarts and updates until they are 30 days old

## Changelog

### 3.0.0
- Files are read by GitHub Copilot CLI, started with `--add-dir /data/uploads`

### 2.5.7
- The **📥 Paste** button, for phones and tablets

### 2.3.7
- Any file type, up to 50 MB, saved to `/data/uploads/` with its own name and a time stamp
- Several files at once, and paste of files copied in a file manager
- Uploads older than 30 days are removed on start

### v1.6.0 (2024-11-23)
- Initial release of image paste feature
- Support for paste, drag-drop, and button upload
- Lightweight Node.js service
- ARM-compatible for Raspberry Pi
