#!/bin/bash
set -e

# Omnius AI Toolkit - Arch Linux Self-Updating Installer
# This script fetches the latest release from GitHub and installs it using makepkg.

echo "🚀 Fetching latest release information..."
REPO="Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases"

# GH_TOKEN / GITHUB_TOKEN is optional: this points at the PUBLIC releases repo,
# so anonymous access works. A token only raises the API rate limit.
GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
auth_curl() {
    if [ -n "$GH_TOKEN" ]; then
        curl -H "Authorization: Bearer ${GH_TOKEN}" "$@"
    else
        curl "$@"
    fi
}

LATEST_RELEASE=$(auth_curl -s "https://api.github.com/repos/$REPO/releases/latest")
if [ -z "$LATEST_RELEASE" ] || printf '%s' "$LATEST_RELEASE" | grep -q '"message": *"Not Found"'; then
    echo "Could not read the latest release for $REPO." >&2
    if [ -z "$GH_TOKEN" ]; then
        echo "Check that a release has been published to ${REPO}." >&2
    else
        echo "Check that a release exists and that the token can read this repository." >&2
    fi
    exit 1
fi
PKGVER=$(echo "$LATEST_RELEASE" | grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n1 | sed -E 's/.*"([^"]*)"$/\1/')
PKGVER="${PKGVER#v}"

if [ -z "$PKGVER" ]; then
    echo "❌ Error: Could not fetch latest version."
    exit 1
fi

# pkgver goes straight into the PKGBUILD and the asset URLs, so a tag_name that
# is not a version number has to stop here rather than become a 404 later.
case "$PKGVER" in
    *[!0-9.a-zA-Z+-]* | "" )
        echo "❌ Error: '$PKGVER' is not a version number." >&2
        exit 1
        ;;
esac

echo "📦 Latest version: v$PKGVER"

# Find asset URLs
URL_X86_64=$(echo "$LATEST_RELEASE" | grep -oP '"browser_download_url": "\K[^"]*amd64\.deb' | head -n 1)
URL_AARCH64=$(echo "$LATEST_RELEASE" | grep -oP '"browser_download_url": "\K[^"]*arm64\.deb' | head -n 1)

if [ -z "$URL_X86_64" ] || [ -z "$URL_AARCH64" ]; then
    echo "❌ Error: Could not find .deb assets for v$PKGVER"
    exit 1
fi

echo "🔍 Downloading assets to calculate checksums..."
TEMP_DIR=$(mktemp -d)
cd "$TEMP_DIR"

wget -q "$URL_X86_64" -O x86_64.deb
wget -q "$URL_AARCH64" -O aarch64.deb

SHA_X86_64=$(sha256sum x86_64.deb | cut -d' ' -f1)
SHA_AARCH64=$(sha256sum aarch64.deb | cut -d' ' -f1)

echo "📝 Generating PKGBUILD..."
# Download PKGBUILD template
auth_curl -fsSL "https://raw.githubusercontent.com/$REPO/main/deploy/arch/PKGBUILD.template" -o PKGBUILD.template

# Replace placeholders
sed -e "s/\${_pkgver}/$PKGVER/g" \
    -e "s|\${_url_x86_64}|$URL_X86_64|g" \
    -e "s|\${_url_aarch64}|$URL_AARCH64|g" \
    -e "s/\${_sha256_x86_64}/$SHA_X86_64/g" \
    -e "s/\${_sha256_aarch64}/$SHA_AARCH64/g" \
    PKGBUILD.template > PKGBUILD

echo "🛠️ Starting installation via makepkg..."
makepkg -si --noconfirm

echo "✅ Installation complete!"
cd - > /dev/null
rm -rf "$TEMP_DIR"
