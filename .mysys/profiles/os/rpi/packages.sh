# Raspberry Pi packages — my Pi is a headless always-on box, so the set leans
# toward security/servicing tools rather than desktop utilities.
declare -A PACKAGES=(
  ["vim"]="vim"
  ["rkhunter"]="rkhunter"
  ["chkrootkit"]="chkrootkit"
  ["ufw"]="ufw"
  ["fail2ban"]="fail2ban"
  ["unattended-upgrades"]="unattended-upgrades"
)