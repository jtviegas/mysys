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
)

# --- special installers (non-package-manager packages) ---
# For tools that are installed via a script (e.g. curl | sh) rather than a
# standard package manager, define them here. The key is the command name,
# the value is the probe command to test if it's already installed.
#
# pi: https://pi.dev  — the Pi coding agent harness
#   - installed via: curl -fsSL https://pi.dev/install.sh | sh
#   - probe: `pi --version`
declare -A SPECIAL_INSTALLERS=(
  ["pi"]="pi --version"
)
