# linux base packages (server- and workstation-safe). Run via `mysys apply`,
# each entry is installed only if the check command is not already on PATH.
declare -A PACKAGES=(
  ["bzip2"]="bzip2"
  ["tar"]="tar"
  ["snapd"]="snap"
  ["vim"]="vim"
  ["ufw"]="ufw"
  ["fail2ban"]="fail2ban"
  ["unattended-upgrades"]="unattended-upgrades"
  ["nodejs"]="nodejs"
  ["npm"]="npm"
  ["rkhunter"]="rkhunter"
  ["chkrootkit"]="chkrootkit"
)