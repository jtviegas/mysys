# shared packages — installed on every system if the check command is missing.
# Format:  declare -A PACKAGES=( ["<manager-name>"]="<path-command-to-probe>" )
#
# <manager-name> is given to `apt install` (Linux) or `brew install` (macOS).
# <path-command-to-probe> is a command run via `command -v` to test presence.
declare -A PACKAGES=(
  ["curl"]="curl"
  ["git"]="git"
  ["wget"]="wget"
  ["shellcheck"]="shellcheck"
  ["htop"]="htop"
  ["age"]="age"
)
