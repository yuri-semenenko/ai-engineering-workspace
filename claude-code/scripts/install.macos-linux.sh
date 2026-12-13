#!/usr/bin/env bash
set -euo pipefail

# Keep a private sibling copy before replacing a different local file.
install_file() {
  local src="$1" dst="$2" backup
  if [ -L "$dst" ] || { [ -e "$dst" ] && [ ! -f "$dst" ]; }; then
    echo "Target is not a regular file: $dst" >&2
    exit 1
  fi
  if [ -f "$dst" ]; then
    if cmp -s "$src" "$dst"; then return 0; fi
    backup="$(mktemp "$dst.pre-assistant-config.XXXXXXXX")"
    cat "$dst" > "$backup"
    echo "Backed up $dst to $backup"
  fi
  cp "$src" "$dst"
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"          # .../claude-code
REPO_ROOT="$(cd "$CONFIG_DIR/.." && pwd)"
PERSONA_DIR="$REPO_ROOT/persona"
TARGET_DIR="$HOME/.claude"

source_dir="$CONFIG_DIR/.claude"
case "$#" in
  0) mode=copy ;;
  1) [ "$1" = --symlink ] || { echo "Usage: $0 [--symlink]" >&2; exit 2; }; mode=symlink ;;
  *) echo "Usage: $0 [--symlink]" >&2; exit 2 ;;
esac
umask 077
mkdir -p "$HOME"
if [ "$mode" = copy ] && [ -L "$TARGET_DIR" ]; then
  echo "Existing link at $TARGET_DIR. Follow the migration steps in claude-code/README.md." >&2
  exit 1
fi
if [ "$mode" = symlink ] && { [ -e "$TARGET_DIR" ] || [ -L "$TARGET_DIR" ]; }; then
  echo "Symlink mode requires an unused target. Existing profile left in place." >&2
  exit 1
fi

# --- 1. Persona: generate the user's own files on first install ---------------
# create-persona.sh prompts when stdin is a TTY and accepts defaults otherwise.
if [ ! -f "$PERSONA_DIR/CLAUDE.md" ]; then
  echo "No persona found yet. Running the persona wizard..."
  bash "$REPO_ROOT/scripts/create-persona.sh"
fi

# Copy only package assets. Existing settings and runtime state stay in place.
if [ "$mode" = symlink ]; then
  echo "WARNING: development link. Changes in this checkout affect the active profile." >&2
  ln -s "$source_dir" "$TARGET_DIR"
else
  mkdir -p "$TARGET_DIR"
  for dir in agents hooks memory-seed.example skills; do
    if [ -L "$TARGET_DIR/$dir" ] || [ -L "$source_dir/$dir" ]; then
      echo "Refusing linked directory: $dir" >&2
      exit 1
    fi
    mkdir -p "$TARGET_DIR/$dir"
  done
  for src in "$source_dir"/agents/*.md "$source_dir"/hooks/*.sh \
             "$source_dir"/memory-seed.example/*.md "$source_dir"/skills/*/*.md \
             "$source_dir"/statusline.sh "$source_dir"/settings.example.json; do
    relative="${src#"$source_dir"/}"
    case "$relative" in skills/synced/*) continue ;; esac
    parent="$(dirname "$relative")"
    if [ -L "$src" ] || [ -L "$source_dir/$parent" ] || [ -L "$TARGET_DIR/$parent" ]; then
      echo "Refusing linked profile asset: $relative" >&2
      exit 1
    fi
    mkdir -p "$TARGET_DIR/$parent"
    install_file "$src" "$TARGET_DIR/$relative"
  done
fi

install_file "$PERSONA_DIR/CLAUDE.md" "$TARGET_DIR/CLAUDE.md"
if [ -f "$PERSONA_DIR/persona.md" ]; then
  install_file "$PERSONA_DIR/persona.md" "$HOME/persona.md"
fi
if [ ! -e "$TARGET_DIR/settings.json" ]; then
  install_file "$source_dir/settings.example.json" "$TARGET_DIR/settings.json"
  echo "Seeded settings.json from settings.example.json."
elif ! cmp -s "$source_dir/settings.example.json" "$TARGET_DIR/settings.json"; then
  echo "Review settings: $TARGET_DIR/settings.json differs from $TARGET_DIR/settings.example.json. Compare permissions and hooks before use."
  if grep -Eq -e "prettier --write|jq -r '[[(]?\.tool_input" "$TARGET_DIR/settings.json"; then
    echo "WARNING: settings.json still has hooks from an earlier version that run Prettier on every write or pass when jq is missing. Merge the hooks from settings.example.json." >&2
  fi
fi

echo "Claude config installed."
echo "Claude config target: $TARGET_DIR"
echo "Codex references are provisioned separately by codex/scripts/install.macos-linux.sh."

if ! jq -ne 'true' >/dev/null 2>&1; then
  echo "WARNING: jq is missing or unusable. The hooks will ask for confirmation until jq works." >&2
fi
