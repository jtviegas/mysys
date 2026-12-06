#!/usr/bin/env bash
# =============================================================================
# mysys_tools_linux — common headless/server-safe tooling for any Linux (non-Pi)
# box. Runs via `mysys apply` (os/linux/run.list) and is idempotent: each tool
# is installed only if its binary is missing. GUI/desktop tooling for laptops
# lives separately in mysys_tools_workstation.sh (role/workstation/run.list),
# so a headless Ubuntu server does not pull in graphical packages.
# =============================================================================
# shellcheck disable=SC1091

lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
# shellcheck disable=SC1090
. "$lib_dir/lib/common.sh"

if [ "$(detect_os)" != "linux" ]; then
  err "[mysys_tools_linux] this script can only run on Linux (non-Pi)"
  exit 1
fi

info "[mysys_tools_linux|in]"

# apt helper: install if the probe command is missing
apt_if_missing(){
  local name="$1"; local probe="$2"
  if command -v "$probe" >/dev/null 2>&1; then
    debug "[mysys_tools_linux] $name already present - skip"
    return 0
  fi
  info "[mysys_tools_linux] installing $name"
  sudo apt-get update >/dev/null 2>&1 || true
  sudo apt-get install -y "$name" || warn "[mysys_tools_linux] apt install failed: $name"
}

# user-ish installer: curl | sh helper
url_if_missing(){
  local name="$1"; local probe="$2"; local url="$3"
  if command -v "$probe" >/dev/null 2>&1; then
    debug "[mysys_tools_linux] $name already present - skip"
    return 0
  fi
  info "[mysys_tools_linux] installing $name"
  curl -LsSf "$url" | bash || warn "[mysys_tools_linux] install failed: $name"
}

apt_if_missing "sox" "sox"
apt_if_missing "gcc" "gcc"
apt_if_missing "xclip" "xclip"

# sox format plugins for additional audio format support
info "[mysys_tools_linux] installing libsox-fmt-all for additional audio formats"
sudo apt-get install -y libsox-fmt-all || warn "[mysys_tools_linux] libsox-fmt-all install failed"
url_if_missing "uv" "uv" "https://astral.sh/uv/install.sh"
url_if_missing "hf" "hf" "https://hf.co/cli/install.sh"
url_if_missing "pi" "pi" "https://pi.dev/install.sh"

# docker (via official apt repo) — present on both servers and workstations
if ! command -v docker >/dev/null 2>&1; then
  info "[mysys_tools_linux] installing docker"
  sudo apt-get remove -y "$(dpkg --get-selections docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc 2>/dev/null | cut -f1)" 2>/dev/null || true
  sudo apt-get update >/dev/null 2>&1 || true
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  sudo apt-get update >/dev/null 2>&1 || true
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
    || warn "[mysys_tools_linux] docker install failed"
  sudo groupadd docker 2>/dev/null || true
  sudo usermod -aG docker "$USER"
fi

url_if_missing "tailscale" "tailscale" "https://tailscale.com/install.sh"
url_if_missing "claude-code" "claude-code" "https://claude.ai/install.sh"

info "[mysys_tools_linux|out]"