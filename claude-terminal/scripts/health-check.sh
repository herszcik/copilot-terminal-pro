#!/usr/bin/with-contenv bashio
# shellcheck shell=bash

# Health check script for the Copilot Terminal Pro add-on
# Validates environment and provides diagnostic information

check_system_resources() {
    bashio::log.info "=== System Resources Check ==="

    # Check available memory
    local mem_total
    local mem_free
    mem_total=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
    mem_free=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)
    bashio::log.info "Memory: ${mem_free}MB free of ${mem_total}MB total"

    if [ "$mem_free" -lt 256 ]; then
        bashio::log.error "Low memory warning: Less than 256MB available"
        bashio::log.info "This may cause installation or runtime issues"
    fi

    # Check disk space in /data
    local disk_free
    disk_free=$(df -m /data | tail -1 | awk '{print $4}')
    bashio::log.info "Disk space in /data: ${disk_free}MB free"

    if [ "$disk_free" -lt 100 ]; then
        bashio::log.error "Low disk space warning: Less than 100MB in /data"
    fi
}

check_directory_permissions() {
    bashio::log.info "=== Directory Permissions Check ==="

    # Check if /data is writable
    if [ -w "/data" ]; then
        bashio::log.info "/data directory: Writable ✓"
    else
        bashio::log.error "/data directory: Not writable ✗"
        return 1
    fi

    # Try to create test directory
    local test_dir="/data/.test_$$"
    if mkdir -p "$test_dir" 2>/dev/null; then
        bashio::log.info "Can create directories in /data ✓"
        rmdir "$test_dir"
    else
        bashio::log.error "Cannot create directories in /data ✗"
        return 1
    fi
}

check_node_installation() {
    bashio::log.info "=== Node.js Installation Check ==="

    if command -v node >/dev/null 2>&1; then
        local node_version
        node_version=$(node --version)
        bashio::log.info "Node.js installed: $node_version ✓"
    else
        bashio::log.error "Node.js not found ✗"
        return 1
    fi

    if command -v npm >/dev/null 2>&1; then
        local npm_version
        npm_version=$(npm --version)
        bashio::log.info "npm installed: $npm_version ✓"
    else
        bashio::log.error "npm not found ✗"
        return 1
    fi
}

check_copilot_cli() {
    bashio::log.info "=== GitHub Copilot CLI Check ==="

    local copilot_path
    if ! copilot_path=$(command -v copilot 2>/dev/null); then
        bashio::log.error "GitHub Copilot CLI not found ✗"
        return 1
    fi
    bashio::log.info "GitHub Copilot CLI found at: ${copilot_path} ✓"

    # Present and executable is not enough: a libc mismatch or a wrong-arch
    # binary leave the file +x but unable to run. Actually run it, under a
    # timeout so a hung binary can't stall startup. The native binary unpacks
    # itself (~350 MB) into $XDG_CACHE_HOME/copilot even for --version, and
    # this runs before run.sh sets the environment up, so point it at the
    # persistent cache the sessions use; the first unpack on slow storage
    # takes a while.
    local output
    if output=$(HOME=/data/home XDG_CACHE_HOME=/data/.cache COPILOT_AUTO_UPDATE=false \
            timeout 120 "$copilot_path" --version 2>&1); then
        bashio::log.info "GitHub Copilot CLI runs: $(printf '%s\n' "$output" | head -n 1) ✓"
    else
        bashio::log.error "GitHub Copilot CLI is present but fails to run ✗"
        bashio::log.info "Output of '${copilot_path} --version':"
        printf '%s\n' "$output" | head -5
        return 1
    fi
}

check_network_connectivity() {
    bashio::log.info "=== Network Connectivity Check ==="

    # Check DNS resolution first
    if host github.com >/dev/null 2>&1 || nslookup github.com >/dev/null 2>&1; then
        bashio::log.info "DNS resolution working ✓"
    else
        bashio::log.error "DNS resolution failing - check network configuration"
        bashio::log.info "Try setting custom DNS servers (e.g., 8.8.8.8, 1.1.1.1)"
    fi

    # Login and the GitHub API
    if curl -s --head --connect-timeout 10 --max-time 15 https://github.com > /dev/null; then
        bashio::log.info "Can reach github.com ✓"
    else
        bashio::log.warning "Cannot reach github.com - logging in to Copilot will fail"
        bashio::log.info "This could be due to:"
        bashio::log.info "  - Network proxy/firewall blocking access"
        bashio::log.info "  - DNS resolution issues"
        bashio::log.info "  - Slow network connection (try increasing timeout)"
    fi

    # Try to reach GitHub Container Registry
    if curl -s --head --connect-timeout 10 --max-time 15 https://ghcr.io > /dev/null; then
        bashio::log.info "Can reach GitHub Container Registry ✓"
    else
        bashio::log.error "Cannot reach GitHub Container Registry (ghcr.io)"
        bashio::log.info "This is likely the cause of installation failures"
        bashio::log.info "Possible solutions:"
        bashio::log.info "  1. Check if your network blocks ghcr.io"
        bashio::log.info "  2. Try using a VPN or different network"
        bashio::log.info "  3. Check VM network adapter settings"
    fi

    # The Copilot API, where every prompt goes
    if curl -s --head --connect-timeout 10 --max-time 15 https://api.githubcopilot.com > /dev/null; then
        bashio::log.info "Can reach the Copilot API ✓"
    else
        bashio::log.warning "Cannot reach api.githubcopilot.com - Copilot will not be able to answer"
    fi
}
run_diagnostics() {
    bashio::log.info "========================================="
    bashio::log.info "Copilot Terminal Pro Health Check"
    bashio::log.info "========================================="

    local errors=0

    check_system_resources || errors=$((errors + 1))
    check_directory_permissions || errors=$((errors + 1))
    check_node_installation || errors=$((errors + 1))
    check_copilot_cli || errors=$((errors + 1))
    check_network_connectivity || errors=$((errors + 1))

    bashio::log.info "========================================="

    if [ "$errors" -eq 0 ]; then
        bashio::log.info "✅ All checks passed successfully!"
    else
        bashio::log.error "❌ $errors check(s) failed"
        bashio::log.info "Please review the errors above"

        # Provide VirtualBox-specific advice if relevant
        if [ -f /proc/modules ] && grep -q vboxguest /proc/modules; then
            bashio::log.info ""
            bashio::log.info "=== VirtualBox Environment Detected ==="
            bashio::log.warning "VirtualBox users commonly experience network issues"
            bashio::log.info ""
            bashio::log.info "Required VM settings:"
            bashio::log.info "  • Memory: At least 2GB RAM (4GB recommended)"
            bashio::log.info "  • Storage: At least 8GB disk space"
            bashio::log.info "  • VirtualBox Guest Additions: MUST be installed"
            bashio::log.info ""
            bashio::log.info "Network adapter configuration:"
            bashio::log.info "  • Recommended: Bridged Adapter mode"
            bashio::log.info "  • Alternative: NAT with port forwarding"
            bashio::log.info "  • Ensure 'Cable Connected' is checked"
            bashio::log.info ""
            bashio::log.info "If installation fails with network timeout:"
            bashio::log.info "  1. Try changing VM network adapter to Bridged mode"
            bashio::log.info "  2. Restart the VM after network changes"
            bashio::log.info "  3. Check if your host firewall blocks container registries"
            bashio::log.info "  4. Try installation during off-peak hours (network congestion)"
            bashio::log.info "  5. Consider using Home Assistant on bare metal or Docker instead"
        fi

        # Check for Proxmox environment
        if [ -f /proc/cpuinfo ] && grep -q "QEMU Virtual CPU" /proc/cpuinfo; then
            bashio::log.info ""
            bashio::log.info "=== Virtual Environment Detected (Possibly Proxmox) ==="
            bashio::log.info "If running in Proxmox, ensure:"
            bashio::log.info "  • VM CPU type is 'host' rather than kvm64/qemu64 for best"
            bashio::log.info "    compatibility; apply with a full VM shutdown + start, not a reboot"
            bashio::log.info "  • VM has sufficient resources (2GB+ RAM)"
            bashio::log.info "  • Network device uses VirtIO (recommended)"
            bashio::log.info "  • Firewall rules allow container registry access"
            bashio::log.info "  • DNS is properly configured in the VM"
        fi
    fi

    return $errors
}

# Run if executed directly
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    run_diagnostics
fi