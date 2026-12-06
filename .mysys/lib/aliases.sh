# shellcheck shell=bash
# mysys :: shared shell aliases
#
# Sourced by the shell include (~/.mysys/_include) so every interactive shell
# gets these. Keep only shell aliases here (they only make sense in an
# interactive shell, unlike env vars which belong in env.sh manifests).
# Add per-host aliases in the gitignored host/<hostname>/ overlay if needed.

alias mysys="mysys.sh"
alias mysys-apply="mysys_apply.sh"