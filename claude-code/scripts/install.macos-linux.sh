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

mkdir -p "$HOME"

# --- 1. Persona: generate the user's own files on first install ---------------
# create-persona.sh prompts when stdin is a TTY and accepts defaults otherwise.
if [ ! -f "$PERSONA_DIR/CLAUDE.md" ]; then
  echo "No persona found yet. Running the persona wizard..."
  bash "$REPO_ROOT/scripts/create-persona.sh"
fi

# --- 2. Symlink the .claude tree (skills, agents, hooks, statusline) ----------
if [ -e "$TARGET_DIR" ] || [ -L "$TARGET_DIR" ]; then
  if [ -L "$TARGET_DIR" ] && [ "$(readlink "$TARGET_DIR")" = "$CONFIG_DIR/.claude" ]; then
    echo "Claude config symlink already points to this repository."
  else
    # Random tail: the timestamp alone collides when the installer runs twice
    # in the same second, and mv onto an existing directory nests instead of
    # replacing.
    backup="$HOME/.claude.backup.$(date +%Y%m%d%H%M%S)-$(printf '%04d' $((RANDOM % 10000)))"
    mv "$TARGET_DIR" "$backup"
    ln -s "$CONFIG_DIR/.claude" "$TARGET_DIR"
    echo "Moved previous Claude config to $backup."
  fi
else
  ln -s "$CONFIG_DIR/.claude" "$TARGET_DIR"
fi

# --- 3. Provision user-specific files (gitignored, live inside the symlink) ---
# CLAUDE.md is read from ~/.claude/CLAUDE.md; the full persona.md sits at ~/.
cp "$PERSONA_DIR/CLAUDE.md" "$CONFIG_DIR/.claude/CLAUDE.md"
[ -f "$PERSONA_DIR/persona.md" ] && install_file "$PERSONA_DIR/persona.md" "$HOME/persona.md"

# settings.json is user-owned; seed it from the example only if absent.
if [ ! -f "$CONFIG_DIR/.claude/settings.json" ]; then
  cp "$CONFIG_DIR/.claude/settings.example.json" "$CONFIG_DIR/.claude/settings.json"
  echo "Seeded settings.json from settings.example.json (edit freely; it is gitignored)."
fi

echo "Claude config installed."
echo "Claude config target: $TARGET_DIR"
echo "Codex references are provisioned separately by codex/scripts/install.macos-linux.sh."

if ! jq -ne 'true' >/dev/null 2>&1; then
  echo "WARNING: jq is missing or unusable. The hooks will ask for confirmation until jq works." >&2
fi
