#!/usr/bin/env bash
# =============================================================================
# mysys_tools_workstation — desktop/GUI tooling for interactive workstations
# only. Runs via `mysys apply` from role/workstation/run.list, so headless
# servers (role=server) never pull in graphical packages.
# =============================================================================
# shellcheck disable=SC1091

lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
# shellcheck disable=SC1090
. "$lib_dir/lib/common.sh"

info "[mysys_tools_workstation|in]"

apt_if_missing(){
  local name="$1"; local probe="$2"
  if command -v "$probe" >/dev/null 2>&1; then
    debug "[mysys_tools_workstation] $name already present - skip"
    return 0
  fi
  info "[mysys_tools_workstation] installing $name"
  sudo apt-get update >/dev/null 2>&1 || true
  sudo apt-get install -y "$name" || warn "[mysys_tools_workstation] apt install failed: $name"
}

snap_if_missing(){
  local name="$1"; local probe="$2"
  if command -v "$probe" >/dev/null 2>&1; then
    debug "[mysys_tools_workstation] $name already present - skip"
    return 0
  fi
  info "[mysys_tools_workstation] installing $name via snap"
  sudo snap install "$name" || warn "[mysys_tools_workstation] snap install failed: $name"
}

snap_if_missing "freecad" "freecad"
snap_if_missing "surfshark" "surfshark"

# foliate (GUI ebook reader) via PPA
if ! command -v foliate >/dev/null 2>&1; then
  info "[mysys_tools_workstation] installing foliate"
  sudo add-apt-repository -y ppa:apandada1/foliate
  sudo apt-get update >/dev/null 2>&1 || true
  sudo apt-get install -y foliate || warn "[mysys_tools_workstation] foliate install failed"
fi

# sdkman
if ! command -v sdk >/dev/null 2>&1; then
  info "[mysys_tools_workstation] installing sdkman"
  curl -s "https://get.sdkman.io" | bash || warn "[mysys_tools_workstation] sdkman install failed"
fi

info "[mysys_tools_workstation|out]"