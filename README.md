# Omnius AI Toolkit — Releases

Public installers and release artifacts for **Omnius AI Toolkit**.

This repository holds no source code. It exists so the install commands below
work without a GitHub token — the application source lives in a private
repository, and its release pipeline mirrors the installers and build artifacts
here on every tagged release.

## Install

**macOS / Linux**

```bash
curl -fsSL https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.sh | bash
```

**Windows (PowerShell)**

```powershell
irm https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.ps1 | iex
```

### Installing a specific version

```bash
curl -fsSL https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.sh | VERSION=4.5.9 bash
```

```powershell
$Version = "4.5.9"; irm https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.ps1 | iex
```

### Arch Linux

```bash
curl -fsSL https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/deploy/arch/install.sh | bash
```

Builds `omnius-ai-toolkit-bin` from `deploy/arch/PKGBUILD.template` against the
latest published release.

## Notes

- **A token is never required.** `GH_TOKEN` / `GITHUB_TOKEN` is read if present,
  but only to raise the anonymous GitHub API rate limit.
- Downloads come from this repository's [Releases](../../releases) page.

## Contents

| Path | Purpose |
| --- | --- |
| `install.sh` | macOS and Linux installer |
| `install.ps1` | Windows installer |
| `deploy/arch/install.sh` | Arch Linux helper — builds and installs the AUR-style package |
| `deploy/arch/PKGBUILD.template` | PKGBUILD used by the Arch helper |

Everything here is generated from the private source repository. Edits made
directly to this repository are overwritten by the next tagged release, so
changes belong upstream.
