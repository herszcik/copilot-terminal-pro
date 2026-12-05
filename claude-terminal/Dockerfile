# The official image is multi-arch: Docker selects amd64 or arm64 itself.
# Keep the base and OCI metadata here; build.yaml is deprecated by Supervisor.
FROM ghcr.io/home-assistant/base:3.24

# Install packages in a single layer to minimize image size
# Node.js and npm kept for image-service dependency. ttyd and tmux are baked in
# (they used to be apk-installed on every boot) so startup never needs the network.
# Install gh from Alpine too, so its build does not depend on GitHub API limits.
# apk upgrade first: the base image is only as fresh as its last publish, and
# Alpine ships security fixes as package revisions in between.
RUN apk upgrade --no-cache \
    && apk add --no-cache \
    nodejs \
    npm \
    bash \
    curl \
    nano \
    python3 \
    py3-pip \
    py3-requests \
    py3-aiohttp \
    py3-yaml \
    py3-beautifulsoup4 \
    jq \
    yq \
    git \
    github-cli \
    vim \
    wget \
    tree \
    tmux \
    ttyd

# Keep npm and pip caches out of /data so they never land in HA backups
# (HOME is /data/home at runtime, so npm's default ~/.npm would persist)
ENV npm_config_cache=/tmp/npm-cache \
    PIP_NO_CACHE_DIR=1

# Home Assistant Supervisor always passes BUILD_ARCH (amd64|aarch64) as a
# --build-arg. TARGETARCH is the automatic BuildKit value and only appears
# when building with `docker buildx --platform ...`; uname is the last resort.
# 32-bit ARM (armv7) was dropped in 2.3.9: Home Assistant no longer ships it.
ARG BUILD_ARCH
ARG TARGETARCH

RUN ADDON_ARCH="${BUILD_ARCH}"; \
    if [ -z "${ADDON_ARCH}" ]; then \
        case "${TARGETARCH}" in \
            amd64) ADDON_ARCH="amd64" ;; \
            arm64) ADDON_ARCH="aarch64" ;; \
        esac; \
    fi; \
    if [ -z "${ADDON_ARCH}" ]; then \
        case "$(uname -m)" in \
            x86_64)        ADDON_ARCH="amd64" ;; \
            aarch64|arm64) ADDON_ARCH="aarch64" ;; \
        esac; \
    fi; \
    case "${ADDON_ARCH}" in \
        amd64|aarch64) ;; \
        *) echo "Unsupported architecture (BUILD_ARCH='${BUILD_ARCH}' TARGETARCH='${TARGETARCH}' uname='$(uname -m)'): this add-on builds for amd64 and aarch64" && exit 1 ;; \
    esac; \
    printf '%s\n' "${ADDON_ARCH}" > /etc/addon-arch && \
    echo "Resolved add-on architecture: ${ADDON_ARCH} (BUILD_ARCH='${BUILD_ARCH}' TARGETARCH='${TARGETARCH}' uname='$(uname -m)')"

# Install GitHub Copilot CLI: the native musl binary, fetched straight from the
# npm registry. The npm package is only a loader for this per-platform binary,
# and linuxmusl builds exist for both add-on architectures; `npm install -g` is
# kept as the fallback if the direct download fails. The smoke test runs with a
# throwaway HOME and no auto-update so nothing from the build lands in the
# image. At runtime Copilot keeps its own updates in $XDG_CACHE_HOME/copilot
# (/data/.cache, left out of backups).
RUN set -o pipefail; \
    ADDON_ARCH=$(cat /etc/addon-arch); \
    case "${ADDON_ARCH}" in \
        amd64)   COPILOT_PKG="linuxmusl-x64" ;; \
        aarch64) COPILOT_PKG="linuxmusl-arm64" ;; \
        *)       COPILOT_PKG="" ;; \
    esac; \
    copilot_works() { HOME=/tmp/copilot-home COPILOT_AUTO_UPDATE=false timeout 60 "$1" --version; }; \
    if [ -n "${COPILOT_PKG}" ] \
        && COPILOT_VERSION=$(curl -fsSL --max-time 60 https://registry.npmjs.org/@github/copilot/latest | jq -r .version) \
        && [ -n "${COPILOT_VERSION}" ] && [ "${COPILOT_VERSION}" != "null" ] \
        && mkdir -p /tmp/copilot-pkg \
        && curl -fsSL --max-time 600 "https://registry.npmjs.org/@github/copilot-${COPILOT_PKG}/-/copilot-${COPILOT_PKG}-${COPILOT_VERSION}.tgz" \
            | tar -xz -C /tmp/copilot-pkg package/copilot \
        && install -m 0755 /tmp/copilot-pkg/package/copilot /usr/local/bin/copilot \
        && copilot_works /usr/local/bin/copilot; then \
        echo "Installed native GitHub Copilot CLI ${COPILOT_VERSION} (${COPILOT_PKG})"; \
    else \
        echo "Direct Copilot download failed; falling back to npm install"; \
        rm -f /usr/local/bin/copilot; \
        npm install -g @github/copilot \
            && COPILOT_NPM_BIN=$(command -v copilot) \
            && copilot_works "${COPILOT_NPM_BIN}" \
            && if [ "${COPILOT_NPM_BIN}" != /usr/local/bin/copilot ]; then \
                ln -sf "${COPILOT_NPM_BIN}" /usr/local/bin/copilot; \
            fi; \
    fi; \
    rm -rf /tmp/copilot-pkg /tmp/copilot-home; \
    if [ ! -x /usr/local/bin/copilot ]; then \
        echo "GitHub Copilot CLI install failed (direct download and npm)" >&2; exit 1; \
    fi

# Install Home Assistant CLI (ha command), latest release
RUN ADDON_ARCH=$(cat /etc/addon-arch); \
    case "${ADDON_ARCH}" in \
        amd64)   HA_ARCH="amd64";   HA_VERSION="latest" ;; \
        aarch64) HA_ARCH="aarch64"; HA_VERSION="latest" ;; \
        *)       echo "Unsupported architecture: ${ADDON_ARCH}" && exit 1 ;; \
    esac && \
    if [ "${HA_VERSION}" = "latest" ]; then \
        echo "Fetching latest Home Assistant CLI version..."; \
        HA_VERSION=$(curl -fsSL https://api.github.com/repos/home-assistant/cli/releases/latest | jq -r '.tag_name'); \
    fi && \
    echo "Installing Home Assistant CLI ${HA_VERSION} for ${HA_ARCH}..." && \
    curl -fsSL -o /usr/bin/ha \
        "https://github.com/home-assistant/cli/releases/download/${HA_VERSION}/ha_${HA_ARCH}" && \
    chmod +x /usr/bin/ha && \
    echo "Home Assistant CLI ${HA_VERSION} installed successfully"

# Home Assistant plugin (current HA syntax, YAML checks after every edit),
# written for Claude Code and installed into Copilot CLI, which runs Claude
# Code plugins. Installed from this local copy on start (setup_ha_plugin in
# run.sh), so startup never needs the network. Pinned to a tag of the
# herszcik fork, which adds the fix for Copilot's apply_patch edits
# (ESJavadex/claude-homeassistant-plugins#12); switch back to an upstream
# release tag once that is merged and released.
ARG HA_PLUGINS_REPO=https://github.com/herszcik/claude-homeassistant-plugins.git
ARG HA_PLUGINS_REF=v2.1.4-copilot.1
RUN git clone --quiet --depth 1 --branch "${HA_PLUGINS_REF}" \
        "${HA_PLUGINS_REPO}" \
        /opt/claude-plugins/claude-homeassistant-plugins \
    && cd /opt/claude-plugins/claude-homeassistant-plugins \
    && rm -rf .git .github homeassistant-config/tests \
    && jq -e '.version' homeassistant-config/.claude-plugin/plugin.json

WORKDIR /config

# Copy and install image service
COPY image-service/ /opt/image-service/
RUN cd /opt/image-service \
    && npm install --production --no-optional \
    && npm cache clean --force \
    && chmod +x server.mjs

# Copy startup script and modular scripts
COPY run.sh /run.sh
COPY scripts/ /opt/scripts/
COPY copilot/ /opt/copilot/
RUN chmod +x /run.sh \
    && chmod +x /opt/scripts/*.sh

# Supervisor supplies config.yaml's version; CI does the same. A local build
# without release arguments is explicitly marked as a development image.
ARG BUILD_VERSION=dev
LABEL org.opencontainers.image.title="Copilot Terminal Pro" \
    org.opencontainers.image.description="GitHub Copilot CLI terminal for Home Assistant with persistent auth, packages and file uploads" \
    org.opencontainers.image.source="https://github.com/herszcik/copilot-terminal-pro" \
    org.opencontainers.image.licenses="MIT" \
    org.opencontainers.image.version="${BUILD_VERSION}"

# Use exec form for better signal handling
CMD ["/run.sh"]
