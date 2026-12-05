#!/usr/bin/env bash
# =============================================================================
# mysys :: shared library
#
# Single source of truth for the boilerplate that used to be copy-pasted into
# every script: directory discovery, logging, and env-file loading.
#
# Source it from any script by locating this file relative to $BASH_SOURCE:
#     lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
#     # then, from a script inside .mysys/bin: source "$MYSYS_LIB"
# It defines $MYSYS_LIB and $MYSYS_ROOT for the caller.
# =============================================================================

# --- shell options -----------------------------------------------------------
shopt -s nullglob

# --- directory discovery -----------------------------------------------------
# _common_here is the folder containing this file (.mysys/lib)
_common_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
MYSYS_LIB="${_common_here}"
MYSYS_ROOT="$(cd "${_common_here}/.." >/dev/null 2>&1 && pwd)"
export MYSYS_LIB MYSYS_ROOT

# --- logging -----------------------------------------------------------------
debug(){ echo " [DEBUG] $(date) ... $1 "; }
info(){  echo " [INFO]  $(date) ->>> $1 "; }
warn(){  echo " [WARN]  $(date) *** $1 "; }
err(){   echo " [ERR]   $(date) !!! $1 "; }
# shellcheck disable=SC2016
log(){ debug "$1"; }

# --- env file constants ------------------------------------------------------
export FILE_VARIABLES=${FILE_VARIABLES:-".variables"}
export FILE_LOCAL_VARIABLES=${FILE_LOCAL_VARIABLES:-".local_variables"}
export FILE_SECRETS=${FILE_SECRETS:-".secrets"}

# --- env file loading --------------------------------------------------------
# load_env_files <dir>    sources .local_variables, .variables, .secrets (if present)
#
# Order matters: local_variables first (most specific), variables, then secrets
# last so secrets can reference variables. Presence is optional; missing files
# are skipped silently (no spurious "creating" warning during apply).
load_env_files(){
  local base="${1:?load_env_files requires a directory}"
  for f in "$FILE_LOCAL_VARIABLES" "$FILE_VARIABLES" "$FILE_SECRETS"; do
    if [ -f "$base/$f" ]; then
      # shellcheck disable=SC1090
      . "$base/$f"
    fi
  done
}

# --- os detection ------------------------------------------------------------
# detect_os   prints one of: macos | rpi | linux | unknown
# A Raspberry Pi OS is reported as "rpi" (not linux) because the RPi is the one
# box with its own profile in this setup.
detect_os(){
  if [[ "$OSTYPE" == "darwin"* ]]; then
    echo "macos"
  elif uname -a 2>/dev/null | grep -qi "rpt-rpi-v8"; then
    echo "rpi"
  elif [ "$(uname -s 2>/dev/null)" = "Linux" ]; then
    echo "linux"
  else
    echo "unknown"
  fi
}

# --- path utilities ---------------------------------------------------------
# expand_tilde <path>    expands leading ~ to $HOME, if present
expand_tilde(){
  local path="$1"
  # If path starts with ~, expand it to $HOME
  if [[ "$path" == ~* ]]; then
    echo "${path/#\~/$HOME}"
  else
    echo "$path"
  fi
}

# --- age secret handling -----------------------------------------------------
# Identity (private key) used to DECRYPT age secrets at shell-load time.
export AGE_IDENTITY="${AGE_IDENTITY:-$HOME/.ssh/id_rsa}"

# load_generated_secrets [file]
# Sources the merged secrets file (values are age ciphertext) then decrypts each
# `export NAME='age1...'` value in place with $AGE_IDENTITY. Machines that do not
# hold the matching private key simply keep the (useless) ciphertext exported.
load_generated_secrets(){
  local file="${1:-$MYSYS_ENV/.generated_secrets}"
  [ -f "$file" ] || return 0
  local line key payload enc dec start_re
  start_re="^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)='(.*)$"
  key=""
  payload=""

  # Parse complete quoted values rather than sourcing ciphertext as shell code.
  # This supports age's multiline armor format and avoids evaluating file content.
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -z "$key" ]; then
      [[ "$line" =~ $start_re ]] || continue
      key="${BASH_REMATCH[1]}"
      payload="${BASH_REMATCH[2]}"
    else
      payload+=$'\n'"$line"
    fi

    if [[ "$line" == *"'" ]]; then
      enc="${payload%\'}"
      if dec="$(printf '%s' "$enc" | age -d -i "$AGE_IDENTITY" 2>/dev/null)"; then
        export "$key=$dec"
      else
        warn "[load_generated_secrets] could not decrypt $key with $AGE_IDENTITY"
      fi
      key=""
      payload=""
    fi
  done < "$file"

  if [ -n "$key" ]; then
    warn "[load_generated_secrets] unterminated encrypted value for $key in $file"
    return 1
  fi
}