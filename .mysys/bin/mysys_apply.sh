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
# Also handles SPECIAL_INSTALLERS (curl|sh scripts) defined in packages.sh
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
  # entry log line, every reconcile_* function logs in/out for observability
  info "[reconcile_symlinks|in]"

  # `layer` = the current profile dir (shared, os/<os>, role/<role>, host/<hostname>)
  # `line` = a single raw line read from symlinks.list
  # `src`  = source path of the symlink (what it points TO)
  # `dst`  = destination path of the symlink (where the link is created)
  local layer line src dst

  # loop over every layer directory passed in (most-general -> most-specific),
  # in order. Later layers can add/override earlier ones because we link in order.
  for layer in "$@"; do

    # if this layer has no `symlinks.list` manifest, skip it entirely.
    # (shopt -s nullglob turned a missing '*.list' into no-match, but `-f` here
    #  is the explicit guard: a layer without a symlinks file just contributes nothing.)
    [ -f "$layer/symlinks.list" ] || continue

    # read the manifest file line by line. `IFS=` (empty) preserves leading/trailing
    # whitespace, and `read -r` disables backslash escapes, so each line is read
    # exactly as written (no word-splitting on spaces).
    # The `|| [ -n "$line" ]` handles a final line with NO trailing newline:
    # `read` returns non-zero (EOF) even when it captured data, which would
    # otherwise silently drop that last line's content.
    while IFS= read -r line || [ -n "$line" ]; do

      # skip truly empty lines (blank entries in the file). `&& continue` keeps
      # the loop body short and makes the intent obvious.
      [ -z "$line" ] && continue

      # skip comment/header lines, i.e. anything whose first char is `#`.
      # The `\#` is an escaped `#` inside the case pattern so it is treated as a
      # literal character, not the start of a bash comment delimiter.
      case "$line" in \#*) continue ;; esac # skip comments

      # split the line on the first `|` (our manifest format: `<src>|<dst>`).
      #   src  = everything BEFORE the first `|`  (the target the link points to)
      #   dst  = everything AFTER  the first `|`  (where the link gets created)
      src="${line%%|*}"; dst="${line#*|}"

      # if there was no `|` (so dst is empty), the line is malformed -> ignore it.
      [ -z "$dst" ] && continue

      # expand `~` to `$HOME` in both src and dst (for user home relative paths)
      src="$(expand_tilde "$src")"; dst="$(expand_tilde "$dst")"

      # resolve src against the layer dir when it is NOT an absolute path
      # (doesn't start with `/`). So `myfile.conf|~/.config/x.conf` becomes
      # `<layer>/myfile.conf`. Absolute src paths pass straight through unchanged.
      # Special case: if src starts with `.mysys/`, it's relative to `$MYSYS_ROOT`
      # (the repo checkout), not the layer dir. So `.mysys/.agents` resolves to
      # `$MYSYS_ROOT/.agents`, not `<layer>/.mysys/.agents`.
      case "$src" in /*) : ;; .mysys/*) src="$MYSYS_ROOT/${src#.mysys/}" ;; *) src="$layer/$src" ;; esac

      # log the link we are about to enforce, for transparency in the output.
      info "[reconcile_symlinks] link $dst -> $src"

      # dry-run mode: only *report* the action, make zero changes to the system.
      # This lets you review `mysys apply --dry-run` without touching anything.
      if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] would link $dst -> $src"

      # normal (non dry-run) mode: actually create the symlink.
      else
        # `ln -s` needs dst's parent dir to exist; create it if missing
        # (`mkdir -p` is a no-op when the dir already exists) so the link
        # can be placed even in a directory that does not exist yet.
        mkdir -p "$(dirname "$dst")"

        # create (or replace) a SYMBOLIC link at `dst` pointing to `src`:
        #   -n  : treat dst as a normal file, NOT a directory (avoids creating a
        #         nested link like `dst/` -> then following it).
        #   -f  : force, i.e. overwrite an existing file/dir/symlink at dst.
        #         This makes reconciliation idempotent and self-healing: re-running
        #         `apply` simply re-points dst to the current src.
        #   || warn : if the link fails (permissions, missing src), log a warning
        #         instead of aborting the whole run -- the script continues.
        ln -sfn "$src" "$dst" || warn "[reconcile_symlinks] ln failed: $dst"
      fi

    # close the while loop, feeding it from the layer's symlinks.list file
    done < "$layer/symlinks.list"
  done

  # exit log line, matching the in/out convention
  info "[reconcile_symlinks|out]"
}

reconcile_run(){
  # entry log line, matching the in/out convention used by every reconcile_*
  info "[reconcile_run|in]"

  # `layer`   = current profile dir (shared, os/<os>, role/<role>, host/<hostname>)
  # `script`  = a repo-relative script path read from run.list
  # `abspath` = `script` resolved to an absolute path rooted at MYSYS_ROOT
  local layer script abspath

  # iterate over the layer dirs from most-general to most-specific, so scripts in
  # later layers run after (and can build on) earlier ones.
  for layer in "$@"; do

    # a layer that has no `run.list` manifest simply contributes nothing.
    [ -f "$layer/run.list" ] || continue

    # read run.list line by line, verbatim (no whitespace splitting/escaping),
    # so each line is exactly one script path (or a comment/blank).
    # The `|| [ -n "$script" ]` handles a final line without a trailing newline
    # (so it isn't silently dropped by `read` returning EOF).
    while IFS= read -r script || [ -n "$script" ]; do

      # skip blank lines.
      [ -z "$script" ] && continue

      # skip comment/header lines (leading `#`). `\#` is an escaped `#` in the
      # case pattern so it's a literal character, not a bash comment delimiter.
      case "$script" in \#*) continue ;; esac

      # run.list paths are repo-relative (e.g. `.mysys/bin/mysys_tools_linux.sh`),
      # so resolve them against MYSYS_ROOT to get an absolute, runnable script.
      # Special case: if path starts with `.mysys/`, strip it since $MYSYS_ROOT
      # already points to `$MYSYS_ROOT/.mysys`. So `.mysys/bin/x.sh` becomes
      # `$MYSYS_ROOT/bin/x.sh`, not `$MYSYS_ROOT/.mysys/bin/x.sh`.
      case "$script" in .mysys/*) abspath="$MYSYS_ROOT/${script#.mysys/}" ;; *) abspath="$MYSYS_ROOT/$script" ;; esac

      # guard: if the resolved file does not exist (typo in manifest, or the
      # script was renamed/removed), log a warning and skip it rather than let
      # `bash` run a non-existent file and break the whole apply.
      if [ ! -f "$abspath" ]; then
        warn "[reconcile_run] script not found: $abspath"
        continue
      fi

      # log which script we are about to execute, for transparency.
      info "[reconcile_run] running $abspath"

      # dry-run mode: only report the script, DO NOT execute it, so the plan can
      # be reviewed without side effects.
      if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] would run $abspath"

      # normal mode: run the script in a fresh `bash` shell (its own process/
      # environment). A script's non-zero exit (failure) is caught by `||` and
      # logged as a warning -- it does NOT abort the remaining scripts, so one
      # failing setup step never prevents the rest from being applied.
      else
        bash "$abspath" || warn "[reconcile_run] script exited non-zero: $abspath"
      fi

    # feed the while loop from this layer's run.list file
    done < "$layer/run.list"
  done

  # exit log line, matching the in/out convention
  info "[reconcile_run|out]"
}

reconcile_services(){
  # Services only make sense on Linux (systemd). For any other OS (macos / rpi
  # reports as its own os), skip the whole function: log why and return early.
  # (rpi is systemd-based too, but its services are handled by os/rpi manifests
  #  only if defined; here we gate purely on the detected 'linux' os value.)
  [ "$OS" = "linux" ] || { debug "[reconcile_services] only on linux (os=$OS) - skip"; return; }

  # entry log line, matching the in/out convention
  info "[reconcile_services|in]"

  # `layer` = current profile dir (shared, os/<os>, role/<role>, host/<hostname>)
  # `svc`   = a systemd unit name read from services.list
  local layer svc

  # iterate over the layer dirs, most-general -> most-specific, so later layers
  # can add services on top of earlier ones.
  for layer in "$@"; do

    # a layer without a `services.list` manifest contributes nothing.
    [ -f "$layer/services.list" ] || continue

    # read the manifest line by line, verbatim (no whitespace splitting/escaping).
    # The `|| [ -n "$svc" ]` handles a final line without a trailing newline
    # (so it isn't silently dropped by `read` returning EOF).
    while IFS= read -r svc || [ -n "$svc" ]; do

      # skip blank lines.
      [ -z "$svc" ] && continue

      # skip comment/header lines (leading `#`). `\#` is an escaped `#` in the
      # case pattern, treated as a literal char, not a bash comment delimiter.
      case "$svc" in \#*) continue ;; esac

      # log each service we are about to enable/start, for transparency.
      info "[reconcile_services] enable+start $svc"

      # dry-run mode: report only, make NO systemctl calls.
      if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] would systemctl enable --now $svc"

      # normal mode: actually enable + start the service.
      #
      # Chain of fallbacks, tried in order; `||` short-circuits as soon as one
      # succeeds, and `>/dev/null 2>&1` keeps systemctl output out of the log:
      #   1. `enable --now`  – enable the unit AND start it in one call.
      #   2. plain `enable`  – fallback: `enable --now` can fail when the unit has
      #      no [Install] section (nothing to enable); plain enable just creates
      #      the symlink and is more lenient.
      #   3. `warn`          – if both attempts fail, log a warning and continue;
      #      a broken/missing unit never aborts the rest of the apply run.
      else
        sudo systemctl enable --now "$svc" >/dev/null 2>&1 \
          || sudo systemctl enable "$svc" >/dev/null 2>&1 \
          || warn "[reconcile_services] failed to enable: $svc"
      fi

    # feed the while loop from this layer's services.list file
    done < "$layer/services.list"
  done

  # exit log line, matching the in/out convention
  info "[reconcile_services|out]"
}

# Reconcile environment variables from all layers and write the merged result to the generated file.
# generated file path: $MYSYS_ROOT/env/.generated_variables
reconcile_secrets(){
  # entry log line, matching the in/out convention
  info "[reconcile_secrets|in]"

  # Each layer's secrets.sh contains shell-style assignments with age-armored
  # ciphertext inside single quotes. Armor is multiline, so collect the entire
  # quoted value before merging it; later layers replace earlier values by name.
  local layer line key payload value gen start_re tmp
  gen="$MYSYS_ROOT/env/.generated_secrets"
  declare -A S
  start_re="^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)='(.*)$"

  for layer in "$@"; do
    [ -f "$layer/secrets.sh" ] || continue
    key=""
    payload=""
    while IFS= read -r line || [ -n "$line" ]; do
      if [ -z "$key" ]; then
        # Start of an export assignment; ignore comments and unrelated lines.
        [[ "$line" =~ $start_re ]] || continue
        key="${BASH_REMATCH[1]}"
        payload="${BASH_REMATCH[2]}"
      else
        # Preserve line breaks in the armored ciphertext.
        payload+=$'\n'"$line"
      fi

      # A trailing quote marks the end of this ciphertext value.
      if [[ "$line" == *"'" ]]; then
        value="${payload%\'}"
        S["$key"]="$value"
        key=""
        payload=""
      fi
    done < "$layer/secrets.sh"

    if [ -n "$key" ]; then
      warn "[reconcile_secrets] unterminated ciphertext for $key in $layer/secrets.sh"
    fi
  done

  if [ "$DRY_RUN" -eq 1 ]; then
    info "[dry-run] would decrypt profile secrets and write $gen with mode 0600"
    local kk
    for kk in $(printf '%s\n' "${!S[@]}" | sort); do
      info "[dry-run]   export $kk=<secret>"
    done
  else
    # Make one temporary, unlocked copy of the SSH identity in the user's
    # private runtime/temp directory. This prompts for the key passphrase once,
    # then lets age decrypt every profile secret without repeated prompts.
    local runtime identity_dir identity_tmp identity_for_age dec
    declare -A D
    if [ "${#S[@]}" -gt 0 ]; then
      if ! command -v age >/dev/null 2>&1; then
        err "[reconcile_secrets] age is required to decrypt profile secrets"
        return 1
      fi
      if [ ! -f "$AGE_IDENTITY" ]; then
        err "[reconcile_secrets] private identity not found: $AGE_IDENTITY"
        return 1
      fi
      if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
        runtime="$XDG_RUNTIME_DIR"
      elif [[ "$OSTYPE" == darwin* ]]; then
        runtime="${TMPDIR:-/tmp}"
      else
        runtime="/run/user/$(id -u)"
      fi
      if [ ! -d "$runtime" ] || [ ! -w "$runtime" ]; then
        err "[reconcile_secrets] no writable Linux runtime directory: $runtime"
        return 1
      fi
      identity_dir="$(mktemp -d "$runtime/mysys-age.XXXXXX")" || {
        err "[reconcile_secrets] could not create private runtime directory"
        return 1
      }
      chmod 0700 "$identity_dir"
      identity_tmp="$identity_dir/identity"
      if ! cp "$AGE_IDENTITY" "$identity_tmp" || ! chmod 0600 "$identity_tmp"; then
        rm -rf "$identity_dir"
        err "[reconcile_secrets] could not prepare temporary identity"
        return 1
      fi

      if grep -q '^AGE-SECRET-KEY-' "$identity_tmp"; then
        # Native age identity files are already usable as-is.
        :
      else
        # SSH identities are copied first, so ssh-keygen never changes the
        # user's original key. Blank passphrase applies only to this temp copy.
        if ! ssh-keygen -y -P '' -f "$identity_tmp" >/dev/null 2>&1; then
          local askpass_script
          askpass_script="$identity_dir/askpass"
          cat > "$askpass_script" <<'ASKPASS'
#!/usr/bin/env bash
printf '%s' "${MYSYS_ASKPASS_PROMPT:?}" >&3 || exit 1
IFS= read -r -s pass <&3 || exit 1
printf '\n' >&3
printf '%s\n' "$pass"
unset pass
ASKPASS
          chmod 0700 "$askpass_script"

          # Force OpenSSH to use this helper even though apply has a TTY, so it
          # shows our wording instead of its generic "Enter old passphrase".
          if ! exec 3<>/dev/tty 2>/dev/null; then
            rm -rf "$identity_dir"
            err "[reconcile_secrets] unlocking the SSH identity requires a terminal"
            return 1
          fi
          if ! MYSYS_ASKPASS_PROMPT="Enter the current passphrase for SSH identity $AGE_IDENTITY: " \
              SSH_ASKPASS="$askpass_script" SSH_ASKPASS_REQUIRE=force DISPLAY="${DISPLAY:-:mysys}" \
              ssh-keygen -p -f "$identity_tmp" -N ''; then
            exec 3>&-
            rm -rf "$identity_dir"
            err "[reconcile_secrets] could not unlock SSH identity"
            return 1
          fi
          exec 3>&-
        fi
      fi
      identity_for_age="$identity_tmp"

      for kk in $(printf '%s\n' "${!S[@]}" | sort); do
        if ! dec="$(printf '%s' "${S[$kk]}" | age -d -i "$identity_for_age" 2>/dev/null)"; then
          rm -rf "$identity_dir"
          err "[reconcile_secrets] could not decrypt $kk; check the identity and recipients"
          return 1
        fi
        D["$kk"]="$dec"
      done
      # Remove the unencrypted temporary identity immediately after decryption.
      rm -rf "$identity_dir"
    fi

    # Write plaintext secrets atomically with owner-only permissions. The
    # generated file is gitignored and sourced by the shell include at startup.
    tmp="$(mktemp "${gen}.XXXXXX")" || {
      err "[reconcile_secrets] could not create temporary output beside $gen"
      return 1
    }
    {
      echo "# generated by mysys apply - plaintext secrets; do not edit or commit"
      local kk
      for kk in $(printf '%s\n' "${!D[@]}" | sort); do
        printf 'export %s=' "$kk"
        printf '%q\n' "${D[$kk]}"
      done
    } > "$tmp" || {
      rm -f "$tmp"
      err "[reconcile_secrets] could not write temporary output"
      return 1
    }
    if chmod 0600 "$tmp" && mv -f "$tmp" "$gen"; then
      info "[reconcile_secrets|out] wrote plaintext $gen (mode 0600)"
    else
      rm -f "$tmp"
      err "[reconcile_secrets] could not safely install $gen"
      return 1
    fi
  fi
}

reconcile_env(){
  # entry log line, matching the in/out convention
  info "[reconcile_env|in]"

  # `layer` = current profile dir (shared, os/<os>, role/<role>, host/<hostname>)
  # `line`  = one raw line read from a layer's env.sh
  # `k`     = the captured variable NAME (regex group 1)
  # `v`     = the captured variable VALUE (regex group 2)
  # `gen`   = path of the generated output file that the merged env is written to
  local layer line k v gen

  # the file where all layers' env vars are merged and rendered. It is sourced
  # by the shell include (~/.mysys/_include), so these exports reach every shell.
  gen="$MYSYS_ROOT/env/.generated_variables"

  # `E` is an associative array mapping variable NAME -> VALUE. Using a map with
  # overwrite semantics is exactly how the "merge, last wins" behaviour works: a
  # later layer that defines the same variable simply overwrites the earlier one,
  # and `E[${!E[@]}]` spans every unique variable across ALL layers.
  declare -A E

  # iterate over the layer dirs, most-general -> most-specific.
  for layer in "$@"; do

    # a layer without an env.sh contributes nothing.
    [ -f "$layer/env.sh" ] || continue

    # read env.sh line by line, verbatim. The `|| [ -n "$line" ]` also handles a
    # final line with no trailing newline (so its export isn't silently dropped).
    while IFS= read -r line || [ -n "$line" ]; do

      # only match lines of the form: `export NAME=value` (optionally indented).
      #   - `[[:space:]]*`      : optional leading spaces/tabs
      #   - `export`            : the literal keyword
      #   - `[[:space:]]+`      : one or more spaces/tabs after `export`
      #   - `([A-Za-z_][A-Za-z0-9_]*)` : CAPTURE (1) the variable name
      #   - `=`                 : literal equals
      #   - `(.*)`              : CAPTURE (2) everything after `=` to end-of-line
      #     (the value; greedy, so values containing `=`, spaces, etc. are kept whole)
      # The match result is stored in the magic array ${BASH_REMATCH[@]}:
      #   BASH_REMATCH[1] = the captured name,  BASH_REMATCH[2] = the captured value.
      if [[ "$line" =~ ^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
        k="${BASH_REMATCH[1]}"; v="${BASH_REMATCH[2]}"

        # store (or overwrite) the variable in the merged map. Non-matching lines
        # (e.g. unrelated text) are simply ignored by the `if` condition.
        E["$k"]="$v"
      fi
    done < "$layer/env.sh"
  done

  # dry-run mode: do not write any file; just report what would be written,
  # listing each merged variable so the plan can be reviewed safely.
  if [ "$DRY_RUN" -eq 1 ]; then
    info "[dry-run] would write $gen"
    local kk
    # iterate over the merged keys in sorted order for deterministic, readable output
    for kk in $(printf '%s\n' "${!E[@]}" | sort); do
      info "[dry-run]   export $kk=${E[$kk]}"
    done

  # normal mode: actually render and write the generated variables file.
  else
    # a brace group `{ ... }` collects stdout into one place; `> "$gen"`
    # redirects the whole block to (overwrite) the generated file. We emit:
    #   1. a header warning it is generated (do not hand-edit),
    #   2. a comment recording what it was merged from,
    #   3. one `export KEY=value` line per merged variable, keys sorted.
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
  reconcile_secrets "${layers[@]}"

  info "[mysys apply|out] done."
}

main "$@"