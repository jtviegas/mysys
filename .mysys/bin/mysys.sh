#!/usr/bin/env bash
# -------------------------------
this_folder="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
if [ -z "$this_folder" ]; then
  this_folder=$(dirname "$(readlink -f "$0")")
fi
# resolve symlinks so git-pull works when ~/.mysys points at a clone
if command -v realpath >/dev/null 2>&1; then
  this_folder="$(realpath "$this_folder")"
elif command -v readlink >/dev/null 2>&1; then
  this_folder="$(readlink -f "$this_folder")"
fi
mysys_folder=$(dirname "$this_folder")
# shellcheck disable=SC2034
env_folder="$mysys_folder/env"
# -------------------------------
# -------------------------------
debug(){
    local __msg="$1"
    echo " [DEBUG] $(date) ... $__msg "
}

info(){
    local __msg="$1"
    echo " [INFO]  $(date) ->>> $__msg "
}

warn(){
    local __msg="$1"
    echo " [WARN]  $(date) *** $__msg "
}

err(){
    local __msg="$1"
    echo " [ERR]   $(date) !!! $__msg "
}

# ---------- CONSTANTS ----------
export FILE_VARIABLES=${FILE_VARIABLES:-".variables"}
export FILE_SECRETS=${FILE_SECRETS:-".secrets"}
export AGE_IDENTITY=${AGE_IDENTITY:-"$HOME/.ssh/id_rsa"}
# -------------------------------
if [ ! -f "$env_folder/$FILE_VARIABLES" ]; then
  warn "we DON'T have a $FILE_VARIABLES variables file - creating it"
  touch "$env_folder/$FILE_VARIABLES"
else
   # shellcheck disable=SC1090
  . "$env_folder/$FILE_VARIABLES"
fi

if [ ! -f "$env_folder/$FILE_SECRETS" ]; then
  warn "we DON'T have a $FILE_SECRETS secrets file - creating it"
  touch "$env_folder/$FILE_SECRETS"
else
   # shellcheck disable=SC1090
  . "$env_folder/$FILE_SECRETS"
fi
# -------------------------------

# ---------- CONSTANTS ----------

export TAR_FILE="mysys.tar.bz2"

# ---------- FUNCTIONS ----------

update(){
  echo "[update|in]"
  _pwd=$(pwd)
  if [ ! -d "$mysys_folder" ]; then
    err "can't find $mysys_folder folder ! sorry I am leaving"
    exit 1
  fi

  # git-aware update: `mysys` can be deployed either as a release tarball
  # (flat ~/.mysys) or as a git clone of this repo (config under ./.mysys).
  local repo_root="$mysys_folder"
  if [ ! -d "$repo_root/.git" ] && [ -d "$(dirname "$repo_root")/.git" ]; then
    repo_root="$(dirname "$repo_root")"
  fi
  cd "$mysys_folder" || exit 1

  if [ -d "$repo_root/.git" ]; then
    info "[update] git clone detected - pulling latest"
    cd "$repo_root" || exit 1
    git pull --ff-only
    # shellcheck disable=SC2181
    [ ! "$?" -eq "0" ] && err "[update] git pull failed" && cd "$_pwd" && return 1
  else
    info "[update] not a git clone - updating via release tarball"
    curl -L https://api.github.com/repos/jtviegas/mysys/releases/latest | grep "browser_download_url.*mysys\.tar\.bz2" | cut -d '"' -f 4 | wget -qi -
    tar xjpvf $TAR_FILE
     # shellcheck disable=SC2181
    [ ! "$?" -eq "0" ] && err "[update] could not untar it" && cd "$_pwd" && return 1
    rm $TAR_FILE*
  fi

  cd "$mysys_folder" || exit 1
  if [ -d "$CLAUDE_FOLDER" ] ; then
    info "[update] claude is here"
    [ ! -d "$CLAUDE_FOLDER/skills" ] && mkdir -p "$CLAUDE_FOLDER/skills"
    cd "$CLAUDE_FOLDER/skills" && ln -sf "$mysys_folder/agent_skills/coder" "coder"
    info "[update] coder skill added to claude"
  fi  

  cd "$_pwd" || exit 1
  echo "[update|out]"
}

ssh_default_key(){
  info "[ssh_default_key|in] ($1)"

  [ -z "$1" ] && err "[ssh_default_key|out] must provide EMAIL parameter" && exit 
  local EMAIL="$1"
	local key="id_rsa"
  local result=0
  if [ ! -f "$HOME/.ssh/${key}" ]; then
  	info "creating new ssh key: ${key}"
  	ssh-keygen -t rsa -b 4096 -C "$EMAIL" && \
  		eval "$(ssh-agent -s)" && \
  		ssh-add ~/.ssh/${key}
  	 result="$?"
  fi 

  local msg="[ssh_default_key|out] => ${result}"
  [ ! "$result" -eq "0" ] && err "$msg" && exit 1
  info "$msg"
}

apply(){
  # delegate to the profile orchestrator, forwarding any args (role / --dry-run)
  shift
  bash "$this_folder/mysys_apply.sh" "$@"
}

secret_add(){
  local name="$1"
  local value="$2"
  local file="$3"
  [ -z "$name" ] && err "[secret_add] NAME required" && usage
  [ -z "$value" ] && err "[secret_add] VALUE required" && usage
  [ -z "$file" ] && err "[secret_add] FILE required" && usage

  # read public key from age recipients file or default SSH key
  local recipient="$MYSYS_ROOT/.age_recipients"
  [ ! -f "$recipient" ] && recipient="$HOME/.ssh/id_rsa.pub"
  [ ! -f "$recipient" ] && err "[secret_add] no recipient key found (need .age_recipients or id_rsa.pub)" && exit 1

  # Request ASCII armor: age's default binary output cannot safely be stored in
  # a Bash variable (command substitution can discard NUL bytes and corrupt it).
  local enc
  enc="$(printf '%s' "$value" | age --armor -R "$recipient" 2>/dev/null)" || {
    err "[secret_add] age encryption failed" && exit 1
  }

  # determine target file
  local target="$file"
  if [ ! -f "$target" ]; then
    warn "[secret_add] creating new file: $target"
    printf '%s\n' "# profile secrets — age-armored ciphertext only" > "$target"
  fi

  # append the complete multiline armor as one single-quoted shell value.
  {
    printf "export %s='" "$name"
    printf '%s' "$enc"
    printf "'\\n"
  } >> "$target"
  info "[secret_add] added $name to $target (age-armored for $recipient)"
}

secret_decrypt(){
  info "[secret_decrypt|in]"
  local file="$1"
  if [ -z "$file" ]; then
    err "[secret_decrypt] FILE required"
    usage
  fi
  if [ ! -f "$file" ]; then
    err "[secret_decrypt] file not found: $file"
    return 1
  fi
  if ! command -v age >/dev/null 2>&1; then
    err "[secret_decrypt] age is not installed"
    return 1
  fi
  if [ ! -f "$AGE_IDENTITY" ]; then
    err "[secret_decrypt] identity not found: $AGE_IDENTITY"
    return 1
  fi

  local line key enc payload start_re
  start_re="^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)='(.*)$"
  key=""
  enc=""
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -z "$key" ]; then
      # Start a single- or multi-line: export NAME='ciphertext
      if [[ "$line" =~ $start_re ]]; then
        key="${BASH_REMATCH[1]}"
        payload="${BASH_REMATCH[2]}"
      else
        continue
      fi
    else
      # Continue accumulating the armored age ciphertext exactly as written.
      payload+=$'\n'"$line"
    fi

    # A closing single quote at end-of-line terminates the exported value.
    if [[ "$line" == *"'" ]]; then
      enc="${payload%\'}"
      if dec="$(printf '%s' "$enc" | age -d -i "$AGE_IDENTITY" 2>/dev/null)"; then
        printf '%s=%s\n' "$key" "$dec"
      else
        err "[secret_decrypt] unable to decrypt $key (wrong identity or invalid ciphertext)"
        key=""; enc=""; payload=""
        return 1
      fi
      key=""; enc=""; payload=""
    fi
  done < "$file"

  if [ -n "$key" ]; then
    err "[secret_decrypt] unterminated encrypted value for $key in $file"
    return 1
  fi
  info "[secret_decrypt|out]"
}

doctor(){
  info "[doctor|in]"
  echo "  host:      ${HOSTNAME:-<unknown>}"
  echo "  user:      ${USER:-<unknown>}"
  echo "  os:        $(uname -srm 2>/dev/null) $(uname -a 2>/dev/null | grep -o 'rpt-rpi-v8' || true)"
  echo "  shell:     $SHELL"
  for c in git curl shellcheck brew apt-get systemctl; do
    if command -v "$c" >/dev/null 2>&1; then
      echo "  $c:        present ($(command -v "$c"))"
    else
      echo "  $c:        NOT FOUND"
    fi
  done
  if [ -f "$mysys_folder/profiles/roles.sh" ]; then
    echo "  profiles:  $mysys_folder/profiles (ok)"
  else
    echo "  profiles:  NOT FOUND (run 'mysys.sh update' first)"
  fi
  info "[doctor|out]"
}

# -------------------------------------
usage(){
  echo -n "mysys version: "
  cat "$this_folder/.version"

  cat <<EOM
  usage:
  $(basename "$0") { command }

    commands:
      - update:                       updates 'mysys' (git pull, or release tarball fallback)
      - apply [role] [--dry-run]      configure this system from the layered profiles
      - doctor                        print environment diagnostics
      - ssh_default_key <EMAIL>       creates a default ssh key if none exists
      - secret add NAME VALUE FILE    encrypts a secret and appends the result to FILE as 'export NAME=result'
      - secret decrypt FILE           show decrypted values from FILE (default: .generated_secrets)
EOM
  exit 1
}

debug "1: $1 2: $2 3: $3 4: $4 5: $5 6: $6 7: $7 8: $8 9: $9"

case "$1" in
  update)
    update
    ;;
  apply)
    apply "$@"
    ;;
  secret)
    shift
    case "$1" in
      add)
        shift
        secret_add "$@"
        ;;
      decrypt)
        secret_decrypt "$2"
        ;;
      *)
        err "[mysys secret] unknown command: $1" && usage
        ;;
    esac
    ;;
  doctor)
    doctor
    ;;
  ssh_default_key)
    ssh_default_key "$2"
    ;;
  *)
    usage
    ;;
esac