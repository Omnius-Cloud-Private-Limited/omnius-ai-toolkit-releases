#!/usr/bin/env bash
# Omnius AI Toolkit Install Script (Linux + macOS)
# Usage: curl -fsSL https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.sh | bash
#
# Environment variables:
#   VERSION     - Install specific version (e.g., "4.1.20"), default: latest
#   DRY_RUN     - Set to "1" to print commands without executing
#   GH_TOKEN    - GitHub token (or GITHUB_TOKEN). OPTIONAL. Downloads come from
#                 the PUBLIC releases repo, so no token is needed; supplying one
#                 only raises the anonymous GitHub API rate limit.
#
# Artifacts live in a public releases repo, separate from the private source
# repo, so this script and everything it fetches are anonymously reachable.

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

REPO="Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases"
# Release-asset name stems, newest first. Releases published before the
# "Omnius AI Toolkit" rebrand carry the older stems, so every stem is tried in
# order — otherwise a VERSION= pin to any existing release 404s and the script
# misreports it as a network failure.
ASSET_STEMS=("Omnius.AI.Toolkit" "Omnius.Toolkit" "Antigravity.Tools")
APP_NAME="Omnius AI Toolkit"
APP_ID="in.omnius.toolkit"
GITHUB_API="https://api.github.com/repos/${REPO}/releases"

# A token makes the private-repo path work; without one we use the public URLs.
GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
auth_curl() {
    if [[ -n "$GH_TOKEN" ]]; then
        curl -H "Authorization: Bearer ${GH_TOKEN}" "$@"
    else
        curl "$@"
    fi
}

# Helper functions
info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1" >&2; exit 1; }

run() {
    if [[ "${DRY_RUN:-0}" == "1" ]]; then
        echo -e "${YELLOW}[DRY-RUN]${NC} $*"
    else
        "$@"
    fi
}

# Show help
show_help() {
    cat << EOF
${APP_NAME} Install Script

Usage:
    curl -fsSL https://raw.githubusercontent.com/${REPO}/main/install.sh | bash

    # Install specific version
    curl -fsSL https://raw.githubusercontent.com/${REPO}/main/install.sh | VERSION=4.3.3 bash

Options:
    --help      Show this help message
    --version   Show script version

Environment Variables:
    VERSION     Install specific version (default: latest)
    DRY_RUN     Set to "1" to preview commands without executing

Supported Platforms:
    - Linux x86_64:  .deb (Debian/Ubuntu), .rpm (Fedora/RHEL), .AppImage (Universal)
    - Linux aarch64: .deb (Debian/Ubuntu), .rpm (Fedora/RHEL), .AppImage (Universal)
    - macOS x86_64:  .dmg
    - macOS arm64:   .dmg

EOF
    exit 0
}

# Detect OS and architecture
detect_platform() {
    OS="$(uname -s)"
    ARCH="$(uname -m)"

    case "$OS" in
        Linux)  PLATFORM="linux" ;;
        Darwin) PLATFORM="macos" ;;
        *)      error "Unsupported OS: $OS. Use install.ps1 for Windows." ;;
    esac

    case "$ARCH" in
        x86_64|amd64)   ARCH_LABEL="x86_64"; DEB_ARCH="amd64"; RPM_ARCH="x86_64" ;;
        aarch64|arm64)  ARCH_LABEL="aarch64"; DEB_ARCH="arm64"; RPM_ARCH="aarch64" ;;
        *)              error "Unsupported architecture: $ARCH" ;;
    esac

    info "Detected: $PLATFORM ($ARCH_LABEL)"
}

# Detect Linux package manager
detect_linux_distro() {
    if [[ "$PLATFORM" != "linux" ]]; then
        return
    fi

    if command -v apt-get &>/dev/null; then
        PKG_MANAGER="apt"
        PKG_EXT="deb"
    elif command -v dnf &>/dev/null; then
        PKG_MANAGER="dnf"
        PKG_EXT="rpm"
    elif command -v yum &>/dev/null; then
        PKG_MANAGER="yum"
        PKG_EXT="rpm"
    else
        PKG_MANAGER="appimage"
        PKG_EXT="AppImage"
        warn "No supported package manager found, using AppImage"
    fi

    info "Package manager: $PKG_MANAGER ($PKG_EXT)"
}

# A version GitHub could plausibly have tagged: 4.6.0, 4.6, 4.6.0-beta.1.
# Every download URL below is built out of this string, so anything that is not
# a version number has to be rejected here rather than pasted into a URL and
# reported later as a mysterious 404.
is_version() {
    [[ "${1:-}" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.-]+)?$ ]]
}

no_release_error() {
    error "No release has been published to ${REPO} yet, so there is nothing to install. See https://github.com/${REPO}/releases"
}

# Get latest or specific version
get_version() {
    if [[ -n "${VERSION:-}" ]]; then
        # Accept "4.6.0" and "v4.6.0" alike - the download URLs add the "v" back,
        # and "vv4.6.0" is a 404 with no useful message.
        RELEASE_VERSION="${VERSION#v}"
        if ! is_version "$RELEASE_VERSION"; then
            error "VERSION='${VERSION}' is not a version number. Use something like VERSION=4.6.0"
        fi
        info "Using specified version: v$RELEASE_VERSION"
        return
    fi

    info "Fetching latest version..."

    # Method 1: the releases API. The status code is kept because "no release
    # published" (404) and "rate limited" (403) call for different advice, and
    # the old code reported both as the latter.
    local response http_code
    response=$(auth_curl -sSL -w '\n%{http_code}' -H "User-Agent: Omnius-Installer" "${GITHUB_API}/latest" 2>/dev/null || true)
    http_code="${response##*$'\n'}"
    response="${response%$'\n'*}"

    if [[ "$http_code" == "404" ]]; then
        no_release_error
    fi

    if [[ "$http_code" == "200" ]]; then
        # `|| true` because pipefail turns "grep matched nothing" into an abort.
        RELEASE_VERSION=$(printf '%s' "$response" \
            | grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' \
            | head -n1 \
            | sed -E 's/.*"([^"]*)"$/\1/' || true)
        RELEASE_VERSION="${RELEASE_VERSION#v}"
        if is_version "$RELEASE_VERSION"; then
            info "Latest version: v$RELEASE_VERSION"
            return
        fi
        RELEASE_VERSION=""
    fi

    # Method 2: the /releases/latest redirect, which is not rate limited.
    # With no release published GitHub redirects to the releases LISTING rather
    # than to a tag, so the /tag/ segment is what separates a version from a URL
    # that would otherwise be substituted into the download path verbatim.
    warn "Release API unavailable (HTTP ${http_code:-none}); trying the releases redirect..."
    local redirect_url
    redirect_url=$(auth_curl -fsSI "https://github.com/${REPO}/releases/latest" 2>/dev/null | grep -i "^location:" | tr -d '\r' | awk '{print $2}' || true)

    if [[ "$redirect_url" == */tag/* ]]; then
        RELEASE_VERSION="${redirect_url##*/tag/}"
        RELEASE_VERSION="${RELEASE_VERSION#v}"
    elif [[ -n "$redirect_url" ]]; then
        # Landed on the listing instead of a tag: the repo has no releases.
        no_release_error
    fi

    if ! is_version "${RELEASE_VERSION:-}"; then
        error "Could not determine the latest version of ${REPO}. Check your network, or pin one with VERSION=4.6.0"
    fi

    info "Latest version: v$RELEASE_VERSION"
}

# Build download URL based on platform and package manager
build_download_url() {
    BASE_URL="https://github.com/${REPO}/releases/download/v${RELEASE_VERSION}"
    local base_url="$BASE_URL"
    CANDIDATE_FILENAMES=()

    case "$PLATFORM" in
        linux)
            case "$PKG_EXT" in
                deb)
                    # <stem>_4.3.0_amd64.deb or _arm64.deb
                    for stem in "${ASSET_STEMS[@]}"; do
                        CANDIDATE_FILENAMES+=("${stem}_${RELEASE_VERSION}_${DEB_ARCH}.deb")
                    done
                    ;;
                rpm)
                    # <stem>-4.3.0-1.x86_64.rpm or -1.aarch64.rpm
                    for stem in "${ASSET_STEMS[@]}"; do
                        CANDIDATE_FILENAMES+=("${stem}-${RELEASE_VERSION}-1.${RPM_ARCH}.rpm")
                    done
                    ;;
                AppImage)
                    # Omnius.AI.Toolkit_4.3.0_amd64.AppImage or _aarch64.AppImage
                    local appimage_arch
                    if [[ "$ARCH_LABEL" == "x86_64" ]]; then
                        appimage_arch="amd64"
                    else
                        appimage_arch="aarch64"
                    fi
                    for stem in "${ASSET_STEMS[@]}"; do
                        CANDIDATE_FILENAMES+=("${stem}_${RELEASE_VERSION}_${appimage_arch}.AppImage")
                    done
                    ;;
            esac
            ;;
        macos)
            local mac_arch
            if [[ "$ARCH_LABEL" == "x86_64" ]]; then
                mac_arch="x64"
            else
                mac_arch="aarch64"
            fi
            for stem in "${ASSET_STEMS[@]}"; do
                CANDIDATE_FILENAMES+=("${stem}_${RELEASE_VERSION}_${mac_arch}.dmg")
            done
            ;;
    esac

    # Default to the newest stem so messages and dry-runs stay readable; the
    # real selection happens in download_installer, which probes each candidate.
    FILENAME="${CANDIDATE_FILENAMES[0]}"
    DOWNLOAD_URL="${base_url}/${FILENAME}"
    info "Download URL: $DOWNLOAD_URL"
}

# Download installer
download_installer() {
    TEMP_DIR=$(mktemp -d)

    info "Downloading ${APP_NAME} v${RELEASE_VERSION}..."

    if [[ "${DRY_RUN:-0}" == "1" ]]; then
        DOWNLOAD_PATH="${TEMP_DIR}/${FILENAME}"
        run curl -fSL --progress-bar -o "$DOWNLOAD_PATH" "$DOWNLOAD_URL"
        success "Dry run: would download $DOWNLOAD_URL"
        return
    fi

    # With a token, resolve asset IDs for this tag once; private assets are only
    # downloadable from /releases/assets/<id> with Accept: application/octet-stream.
    local assets_json=""
    if [[ -n "$GH_TOKEN" ]]; then
        assets_json=$(auth_curl -fsSL -H "User-Agent: Omnius-Installer" \
            "${GITHUB_API}/tags/v${RELEASE_VERSION}" 2>/dev/null || true)
    fi

    local candidate url asset_id
    for candidate in "${CANDIDATE_FILENAMES[@]}"; do
        DOWNLOAD_PATH="${TEMP_DIR}/${candidate}"

        if [[ -n "$assets_json" ]]; then
            # One line per asset object. Everything from "uploader" onward is
            # dropped first: that nested object has its own "id"/"url", and a
            # greedy match would return the uploader's id instead of the asset's.
            asset_id=$(printf '%s' "$assets_json" \
                | tr -d ' \n' \
                | sed 's/},{/}\
{/g' \
                | grep -F "\"name\":\"${candidate}\"" \
                | sed 's/"uploader".*//' \
                | sed -n 's/.*"id":\([0-9][0-9]*\).*/\1/p' \
                | head -n1 || true)
            if [[ -n "${asset_id:-}" ]]; then
                if auth_curl -fSL --progress-bar -H "Accept: application/octet-stream" \
                     -o "$DOWNLOAD_PATH" "https://api.github.com/repos/${REPO}/releases/assets/${asset_id}"; then
                    FILENAME="$candidate"
                    DOWNLOAD_URL="https://api.github.com/repos/${REPO}/releases/assets/${asset_id}"
                    success "Downloaded to $DOWNLOAD_PATH"
                    return
                fi
                rm -f "$DOWNLOAD_PATH"
            fi
        fi

        url="${BASE_URL}/${candidate}"
        if curl -fSL --progress-bar -o "$DOWNLOAD_PATH" "$url"; then
            FILENAME="$candidate"
            DOWNLOAD_URL="$url"
            success "Downloaded to $DOWNLOAD_PATH"
            return
        fi
        rm -f "$DOWNLOAD_PATH"
        warn "Not published under this name: $candidate"
    done

    if [[ -z "$GH_TOKEN" ]]; then
        error "Download failed for v${RELEASE_VERSION}. Tried: ${CANDIDATE_FILENAMES[*]}. Check that this release exists at ${REPO}."
    fi
    error "Download failed for v${RELEASE_VERSION}. Tried: ${CANDIDATE_FILENAMES[*]}. Check that this release exists and has assets."
}

# Install on Linux
install_linux() {
    info "Installing ${APP_NAME}..."

    case "$PKG_MANAGER" in
        apt)
            run sudo dpkg -i "$DOWNLOAD_PATH"
            run sudo apt-get install -f -y  # Fix dependencies if needed
            ;;
        dnf)
            run sudo dnf install -y "$DOWNLOAD_PATH"
            ;;
        yum)
            run sudo yum install -y "$DOWNLOAD_PATH"
            ;;
        appimage)
            local install_dir="${HOME}/.local/bin"
            run mkdir -p "$install_dir"
            run chmod +x "$DOWNLOAD_PATH"
            run cp "$DOWNLOAD_PATH" "${install_dir}/omnius-ai-toolkit"

            # Drop pre-rebrand binaries; otherwise the old name stays on PATH and
            # silently launches a stale build against the same ~/.omnius_ai_toolkit
            # and port 8045.
            local old_bin
            for old_bin in omnius-toolkit antigravity-tools antigravity-manager; do
                if [[ -e "${install_dir}/${old_bin}" ]]; then
                    info "Removing superseded ${install_dir}/${old_bin}"
                    run rm -f "${install_dir}/${old_bin}"
                fi
            done

            if [[ ":$PATH:" != *":${install_dir}:"* ]]; then
                warn "Add ${install_dir} to your PATH to run omnius-ai-toolkit from anywhere"

                local shell_name rc_file export_line
                shell_name="$(basename "${SHELL:-/bin/bash}")"
                case "$shell_name" in
                    zsh)  rc_file="$HOME/.zshrc" ;;
                    fish) rc_file="$HOME/.config/fish/config.fish" ;;
                    *)    rc_file="$HOME/.bashrc" ;;
                esac

                export_line="export PATH=\"${install_dir}:\$PATH\""
                [[ "$shell_name" == "fish" ]] && export_line="fish_add_path ${install_dir}"

                if [[ -f "$rc_file" ]] && grep -qF "$install_dir" "$rc_file" 2>/dev/null; then
                    info "PATH entry already in $rc_file"
                else
                    run sh -c "printf '%s\n' \"\$1\" >> \"\$2\"" _ "$export_line" "$rc_file"
                    info "Added ${install_dir} to PATH in $rc_file"
                    warn "Run: source $rc_file  (or restart terminal)"
                fi
            fi
            ;;
    esac

    success "${APP_NAME} installed successfully!"
}

# Install on macOS
install_macos() {
    info "Installing ${APP_NAME}..."

    if [[ "${DRY_RUN:-0}" == "1" ]]; then
        echo -e "${YELLOW}[DRY-RUN]${NC} hdiutil attach $DOWNLOAD_PATH -nobrowse -noautoopen"
        echo -e "${YELLOW}[DRY-RUN]${NC} cp -R <mount>/${APP_NAME}.app /Applications/"
        echo -e "${YELLOW}[DRY-RUN]${NC} hdiutil detach <mount>"
        echo -e "${YELLOW}[DRY-RUN]${NC} sudo xattr -rd com.apple.quarantine /Applications/${APP_NAME}.app"
        return
    fi

    # Mount DMG
    local mount_output mount_point
    mount_output=$(hdiutil attach "$DOWNLOAD_PATH" -nobrowse -noautoopen 2>&1)
    mount_point=$(echo "$mount_output" | grep -o '/Volumes/.*' | head -n1)

    if [[ -z "$mount_point" ]]; then
        error "Failed to mount DMG. Output: $mount_output"
    fi

    # Copy app to /Applications. Pre-rebrand names must be removed too, or the
    # upgrade leaves a second app bundle behind with its own Launchpad entry.
    local existing_app
    for existing_app in "${APP_NAME}" "Omnius Toolkit" "Antigravity Tools"; do
        if [[ -d "/Applications/${existing_app}.app" ]]; then
            info "Removing existing installation: ${existing_app}.app"
            rm -rf "/Applications/${existing_app}.app"
        fi
    done
    cp -R "${mount_point}/${APP_NAME}.app" /Applications/

    # Unmount DMG
    hdiutil detach "$mount_point" -quiet 2>/dev/null || true

    # Remove quarantine attribute to avoid "app is damaged" error
    info "Removing quarantine attribute..."
    sudo xattr -rd com.apple.quarantine "/Applications/${APP_NAME}.app" 2>/dev/null || true

    success "${APP_NAME} installed to /Applications!"
}

# Cleanup
cleanup() {
    if [[ -n "${TEMP_DIR:-}" ]] && [[ -d "$TEMP_DIR" ]]; then
        rm -rf "$TEMP_DIR"
    fi
}

# Main
main() {
    for arg in "$@"; do
        case "$arg" in
            --help|-h)    show_help ;;
            --version|-v) echo "install.sh v1.0.0"; exit 0 ;;
        esac
    done

    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}    ${APP_NAME} Installer${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""

    trap cleanup EXIT

    detect_platform
    detect_linux_distro
    get_version
    build_download_url
    download_installer

    case "$PLATFORM" in
        linux) install_linux ;;
        macos) install_macos ;;
    esac

    echo ""
    success "Installation complete!"
    echo ""
    info "Launch '${APP_NAME}' from your application menu or launcher."
    echo ""
}

main "$@"
