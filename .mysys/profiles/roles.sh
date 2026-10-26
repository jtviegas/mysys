# mysys :: host -> role assignment
#
# The role for the current host is resolved in this order:
#   1. `mysys apply <role>`   (explicit CLI argument wins)
#   2. profiles/.roles.local.sh  (gitignored, per-machine overrides)
#   3. THIS file                 (committed defaults)
#   4. cached host/<hostname>/role (written by the first apply)
#
# Add entries here for hosts you know about. Unknown hosts fall back to the
# "workstation" role unless told otherwise, so a fresh laptop "just works".

declare -A ROLES_BY_HOST=(
  # two Ubuntu servers sharing the same "server" role
  ["my-ubuntu-server-1"]="server"
  ["my-ubuntu-server-2"]="server"
)
