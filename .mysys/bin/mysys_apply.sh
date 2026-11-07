#!/usr/bin/env bash
# =============================================================================
# mysys apply
#
# Single entrypoint that configures "right" for the current system:
#   mysys apply [role] [--dry-run]
#
# It auto-detects the OS, resolves the host's role, merges the layered profile
# manifests (shared < os < role < host), and reconciles them idempotently.
#
# Two boxes that share a role (e.g. two Ubuntu servers) get identical config;
# anything machine-specific lives in the gitignored host/<hostname>/ overlay.
# =============================================================================
# shellcheck disable=SC1091,SC2034,SC2154

# --- shared lib (logging, detect_os, env loading, vendored bashutils) --------
lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
# shellcheck disable=SC1090
. "$lib_dir/lib/common.sh"

# --- constants & state -------------------------------------------------------
PROFILES_DIR="$MYSYS_ROOT/profiles"
HOST="${HOSTNAME:-localhost}"
DRY_RUN=0
OS="$(detect_os)"
ROLE=""

usage(){
  cat <<EOM
  usage:
  $(basename "$0") [role] [options]

    role:     workstation | server       (default: resolved from host, see profiles/)
    options:
      --dry-run, -n        print what would be done without doing it
      -h, --help           this help

  examples:
    $0                       # apply for this host, role auto-detected
    $0 server                # apply as a server (identical to other servers)
    $0 server --dry-run      # review the plan without applying
EOM
  exit 1
}

# --- role resolution (precedence: CLI > .roles.local > roles.sh > host cache) --
resolve_role(){
  local cli_role="${1:-}"
  [ -n "$cli_role" ] && { echo "$cli_role"; return; }

  declare -A ROLES_BY_HOST
  local f
  for f in "$PROFILES_DIR/roles.sh" "$PROFILES_DIR/.roles.local.sh"; do
    if [ -f "$f" ]; then
      # shellcheck disable=SC1090
      . "$f"
    fi
  done

  if [ -n "${ROLES_BY_HOST[$HOST]+x}" ]; then
    echo "${ROLES_BY_HOST[$HOST]}"; return
  fi
  if [ -f "$PROFILES_DIR/host/$HOST/role" ]; then
    cat "$PROFILES_DIR/host/$HOST/role"; return
  fi
  echo "workstation"
}

# --- layer resolution ---------------------------------------------------------
resolve_layers(){
  echo "$PROFILES_DIR/shared"
  echo "$PROFILES_DIR/os/$OS"
  echo "$PROFILES_DIR/role/$ROLE"
  echo "$PROFILES_DIR/host/$HOST"
}

# --- manifest reconciliation --------------------------------------------------

# merge_packages: fold each layer's `declare -A PACKAGES` into MERGED_PACKAGES
# get each layer packages
merge_packages(){
  declare -gA MERGED_PACKAGES=()
  local layer k
  for layer in "$@"; do
    if [ -f "$layer/packages.sh" ]; then
      unset PACKAGES
      declare -A PACKAGES=()
      # shellcheck disable=SC1090
      . "$layer/packages.sh"
      for k in "${!PACKAGES[@]}"; do
        MERGED_PACKAGES["$k"]="${PACKAGES[$k]}"
      done
    fi
  done
}

# reconcile_packages: install packages from MERGED_PACKAGES if not already present
reconcile_packages(){
  info "[reconcile_packages|in] (os=$OS)"
  [ "${#MERGED_PACKAGES[@]}" -gt 0 ] && [ "$DRY_RUN" -eq 0 ] && { 
    if [ "$OS" = "macos" ]; then
      command -v brew >/dev/null 2>&1 || warn "brew not found - skipping package install"
    else
      sudo apt-get update >/dev/null 2>&1 || warn "apt-get update failed" 
    fi
  }
  local app cmd
  for app in "${!MERGED_PACKAGES[@]}"; do
    cmd="${MERGED_PACKAGES[$app]}"
    if command -v "$cmd" >/dev/null 2>&1; then
      debug "[reconcile_packages] $app already installed (probe=$cmd) - skip"
      continue
    fi
    info "[reconcile_packages] installing $app via $OS"
    if [ "$DRY_RUN" -eq 1 ]; then
      info "[dry-run] would install: $app"
      continue
    fi
    if [ "$OS" = "macos" ]; then
      brew install "$app" || warn "[reconcile_packages] brew install failed: $app"
    else
      sudo apt-get install -y "$app" || warn "[reconcile_packages] apt install failed: $app"
    fi
  done
  info "[reconcile_packages|out]"
}

reconcile_symlinks(){
  info "[reconcile_symlinks|in]"
  local layer line src dst
  for layer in "$@"; do
    [ -f "$layer/symlinks.list" ] || continue
    while IFS= read -r line; do
      [ -z "$line" ] && continue
      case "$line" in \#*) continue ;; esac
      src="${line%%|*}"; dst="${line#*|}"
      [ -z "$dst" ] && continue
      case "$src" in /*) : ;; *) src="$layer/$src" ;; esac
      info "[reconcile_symlinks] link $dst -> $src"
      if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] would link $dst -> $src"
      else
        mkdir -p "$(dirname "$dst")"
        ln -sfn "$src" "$dst" || warn "[reconcile_symlinks] ln failed: $dst"
      fi
    done < "$layer/symlinks.list"
  done
  info "[reconcile_symlinks|out]"
}

reconcile_run(){
  info "[reconcile_run|in]"
  local layer script abspath
  for layer in "$@"; do
    [ -f "$layer/run.list" ] || continue
    while IFS= read -r script; do
      [ -z "$script" ] && continue
      case "$script" in \#*) continue ;; esac
      abspath="$MYSYS_ROOT/$script"
      if [ ! -f "$abspath" ]; then
        warn "[reconcile_run] script not found: $abspath"
        continue
      fi
      info "[reconcile_run] running $abspath"
      if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] would run $abspath"
      else
        bash "$abspath" || warn "[reconcile_run] script exited non-zero: $abspath"
      fi
    done < "$layer/run.list"
  done
  info "[reconcile_run|out]"
}

reconcile_services(){
  [ "$OS" = "linux" ] || { debug "[reconcile_services] only on linux (os=$OS) - skip"; return; }
  info "[reconcile_services|in]"
  local layer svc
  for layer in "$@"; do
    [ -f "$layer/services.list" ] || continue
    while IFS= read -r svc; do
      [ -z "$svc" ] && continue
      case "$svc" in \#*) continue ;; esac
      info "[reconcile_services] enable+start $svc"
      if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] would systemctl enable --now $svc"
      else
        sudo systemctl enable --now "$svc" >/dev/null 2>&1 \
          || sudo systemctl enable "$svc" >/dev/null 2>&1 \
          || warn "[reconcile_services] failed to enable: $svc"
      fi
    done < "$layer/services.list"
  done
  info "[reconcile_services|out]"
}

reconcile_env(){
  info "[reconcile_env|in]"
  local layer line k v gen
  gen="$MYSYS_ROOT/env/.generated_variables"
  declare -A E
  for layer in "$@"; do
    [ -f "$layer/env.sh" ] || continue
    while IFS= read -r line; do
      if [[ "$line" =~ ^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
        k="${BASH_REMATCH[1]}"; v="${BASH_REMATCH[2]}"
        E["$k"]="$v"
      fi
    done < "$layer/env.sh"
  done
  if [ "$DRY_RUN" -eq 1 ]; then
    info "[dry-run] would write $gen"
    local kk
    for kk in $(printf '%s\n' "${!E[@]}" | sort); do
      info "[dry-run]   export $kk=${E[$kk]}"
    done
  else
    {
      echo "# generated by mysys apply - do not edit manually"
      echo "# merged from: profiles/{shared,os/<$OS>,role/<$ROLE>,host/<$HOST> }/env.sh (last wins, override in your host dir)"
      local kk
      for kk in $(printf '%s\n' "${!E[@]}" | sort); do
        echo "export $kk=${E[$kk]}"
      done
    } > "$gen"
    info "[reconcile_env|out] wrote $gen"
  fi
}

# --- main --------------------------------------------------------------------
main(){
  local arg role cli_role=""
  for arg in "$@"; do
    case "$arg" in
      -h|--help) usage ;;
      -n|--dry-run) DRY_RUN=1 ;;
      -*) err "unknown option: $arg"; usage ;;
      *) cli_role="$arg" ;;
    esac
  done

  if [ "$OS" = "unknown" ]; then
    err "[mysys apply] unsupported OS" && exit 1
  fi

  ROLE="$(resolve_role "$cli_role")"

  info "[mysys apply|in] host=$HOST os=$OS role=$ROLE$([ "$DRY_RUN" -eq 1 ] && echo ' (dry-run)' )"

  # persist resolved role so a bare `mysys apply` repeats it this host
  if [ "$DRY_RUN" -eq 0 ]; then
    mkdir -p "$PROFILES_DIR/host/$HOST"
    echo "$ROLE" > "$PROFILES_DIR/host/$HOST/role"
  fi

  local layers
  mapfile -t layers < <(resolve_layers)
  for l in "${layers[@]}"; do debug "[layer] $l"; done

  merge_packages "${layers[@]}"
  reconcile_packages
  reconcile_symlinks "${layers[@]}"
  reconcile_run "${layers[@]}"
  reconcile_services "${layers[@]}"
  reconcile_env "${layers[@]}"

  info "[mysys apply|out] done."
}

main "$@"