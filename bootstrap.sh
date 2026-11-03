#!/usr/bin/env bash
# =============================================================================
# mysys bootstrap — install mysys on a (possibly brand-new) system.
#
#   curl -LsSf https://raw.githubusercontent.com/jtviegas/mysys/main/bootstrap.sh | bash
#
# What it does (all idempotent / safe to re-run):
#   1. git clone the repo to ~/mysys-src   (or `git pull` if already there)
#   2. symlink ~/.mysys -> ~/mysys-src/.mysys  so canonical paths work
#   3. wire `. ~/.mysys/_include` into the detected shell profile (once)
#
# It does NOT run `mysys apply`: installing packages needs sudo and a role, so
# that stays a deliberate, interactive step (see message at the end).
#
# Override the source repo:  MYSYS_REPO_URL=... bash bootstrap.sh
# =============================================================================
set -euo pipefail

REPO_URL="${MYSYS_REPO_URL:-git@github.com:jtviegas/mysys.git}"
SRC="${MYSYS_SRC_DIR:-$HOME/mysys-src}"
TARGET="${MYSYS_TARGET:-$HOME/.mysys}"
INCLUDE_LINE=". \"$TARGET/_include\"  # mysys"

echo "[bootstrap|in]"

# --- 1. clone or refresh the source ------------------------------------------
if [ ! -d "$SRC/.git" ]; then
  echo "[bootstrap] cloning mysys ($REPO_URL) -> $SRC"
  git clone "$REPO_URL" "$SRC"
else
  echo "[bootstrap] refreshing $SRC"
  git -C "$SRC" pull --ff-only >/dev/null 2>&1 && echo "[bootstrap] refreshed." || echo "[bootstrap] pull skipped (not current / offline)"
fi
[ -d "$SRC/.mysys" ] || { echo "[bootstrap] ERR: repo has no .mysys at $SRC/.mysys" >&2; exit 1; }

# --- 2. point ~/.mysys at the config inside the clone -------------------------
if [ -e "$TARGET" ] && [ ! -L "$TARGET" ]; then
  echo "[bootstrap] $TARGET already exists and is not a symlink - leaving it untouched."
else
  ln -sfn "$SRC/.mysys" "$TARGET"
  echo "[bootstrap] linked $TARGET -> $SRC/.mysys"
fi

# --- 3. source the include from the shell profile -----------------------------
PROFILE=""
for p in "$HOME/.zprofile" "$HOME/.zshrc" "$HOME/.bash_profile" "$HOME/.bashrc" "$HOME/.profile"; do
  [ -f "$p" ] && PROFILE="$p" && break
done
PROFILE="${PROFILE:-$HOME/.profile}"

if grep -qs 'mysys/_include' "$PROFILE" 2>/dev/null; then
  echo "[bootstrap] $PROFILE already sources mysys include."
else
  {
    echo ""
    echo "# mysys"
    echo "$INCLUDE_LINE"
  } >> "$PROFILE"
  echo "[bootstrap] added to $PROFILE:  $INCLUDE_LINE"
fi

# --- done ---------------------------------------------------------------------
echo "[bootstrap|out]"
echo ""
echo "  mysys is installed."
echo "  Next (in a NEW shell so the include is active):"
echo "    1. ~/.mysys/bin/mysys.sh doctor      # sanity check"
echo "    2. ~/.mysys/bin/mysys.sh apply      # configure this system (role auto-detected)"
echo "       ~/.mysys/bin/mysys.sh apply --dry-run   # review first, without changing anything"