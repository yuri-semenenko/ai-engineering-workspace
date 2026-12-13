#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

# Build only the package surface these tests need. Generated persona files are
# gitignored and deliberately excluded, so local runs cannot overwrite a user's
# real profile and start from the same state as a fresh clone.
REPO="$TEST_ROOT/repo"
mkdir -p "$REPO/scripts" "$REPO/persona"
cp -R "$SOURCE_ROOT/codex" "$REPO/codex"
cp -R "$SOURCE_ROOT/gemini" "$REPO/gemini"
cp -R "$SOURCE_ROOT/copilot" "$REPO/copilot"
cp "$SOURCE_ROOT/scripts/create-persona.sh" "$REPO/scripts/create-persona.sh"

expect() {
  case "$2" in
    *"$1"*) ;;
    *) echo "missing from $3 output: $1"; printf '%s\n' "$2"; exit 1 ;;
  esac
}

reject() {
  case "$2" in
    *"$1"*) echo "unexpected in $3 output: $1"; printf '%s\n' "$2"; exit 1 ;;
    *) ;;
  esac
}

expect_outcome() {
  local context="$1"
  local label="$2"
  local output="$3"
  local lines
  lines="$(printf '%s\n' "$output" | grep -c '^Persona:')"
  [ "$lines" -eq 1 ] || {
    echo "$context emitted $lines Persona outcomes"
    printf '%s\n' "$output"
    exit 1
  }
  expect "Persona: $label" "$output" "$context"
}

# No generated source: every package installs its committed template and names
# the available full-repository wizard. The reported count must match the file
# that actually landed.
codex_home="$TEST_ROOT/homes/codex-template"
out="$(bash "$REPO/codex/scripts/install.macos-linux.sh" "$codex_home")"
expect_outcome codex-template 'TEMPLATE ONLY' "$out"
count="$(grep -c '{{' "$codex_home/references/persona.md")"
expect "$count unfilled {{PLACEHOLDER}} line(s)" "$out" codex-template
expect 'Run: bash ' "$out" codex-template

gemini_home="$TEST_ROOT/homes/gemini-template"
out="$(bash "$REPO/gemini/scripts/install.macos-linux.sh" "$gemini_home")"
expect_outcome gemini-template 'TEMPLATE ONLY' "$out"
count="$(grep -c '{{' "$gemini_home/GEMINI.md")"
expect "$count unfilled {{PLACEHOLDER}} line(s)" "$out" gemini-template
expect 'Run: bash ' "$out" gemini-template

copilot_home="$TEST_ROOT/homes/copilot-template"
out="$(bash "$REPO/copilot/scripts/install.macos-linux.sh" "$copilot_home")"
expect_outcome copilot-template 'TEMPLATE ONLY' "$out"
count="$(grep -c '{{' "$copilot_home/.copilot/copilot-instructions.md")"
expect "$count unfilled {{PLACEHOLDER}} line(s)" "$out" copilot-template
expect 'Run: bash ' "$out" copilot-template
expect 'For repository-level setup' "$out" copilot-template

# Existing but half-filled sources are a separate state and require a
# source-specific remedy. Two lines make the reported count observable.
printf 'Role: {{ROLE}}\nStack: {{STACK}}\n' > "$REPO/persona/persona.md"
printf 'Role: {{ROLE}}\nStack: {{STACK}}\n' > "$REPO/persona/CLAUDE.md"
printf 'Role: {{ROLE}}\nStack: {{STACK}}\n' > "$REPO/persona/copilot-instructions.md"

out="$(bash "$REPO/codex/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/codex-incomplete")"
expect_outcome codex-incomplete INCOMPLETE "$out"
expect '2 unfilled {{PLACEHOLDER}} line(s)' "$out" codex-incomplete
expect "Finish filling $REPO/persona/persona.md" "$out" codex-incomplete

out="$(bash "$REPO/gemini/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/gemini-incomplete")"
expect_outcome gemini-incomplete INCOMPLETE "$out"
expect '2 unfilled {{PLACEHOLDER}} line(s)' "$out" gemini-incomplete
expect "Finish filling $REPO/persona/CLAUDE.md" "$out" gemini-incomplete

out="$(bash "$REPO/copilot/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/copilot-incomplete")"
expect_outcome copilot-incomplete INCOMPLETE "$out"
expect '2 unfilled {{PLACEHOLDER}} line(s)' "$out" copilot-incomplete
expect "Finish filling $REPO/persona/copilot-instructions.md" "$out" copilot-incomplete

# A complete generated source must produce the one success outcome and name the
# exact file it copied.
printf 'Role: Staff Engineer\n' > "$REPO/persona/persona.md"
printf 'Role: Staff Engineer\n' > "$REPO/persona/CLAUDE.md"
printf 'Role: Staff Engineer\n' > "$REPO/persona/copilot-instructions.md"

out="$(bash "$REPO/codex/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/codex-filled")"
expect_outcome codex-filled 'installed from' "$out"
expect "$REPO/persona/persona.md" "$out" codex-filled

out="$(bash "$REPO/gemini/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/gemini-filled")"
expect_outcome gemini-filled 'installed from' "$out"
expect "$REPO/persona/CLAUDE.md" "$out" gemini-filled

out="$(bash "$REPO/copilot/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/copilot-filled")"
expect_outcome copilot-filled 'installed from' "$out"
expect "$REPO/persona/copilot-instructions.md" "$out" copilot-filled

# Same-path/different-type must fail before cp can nest the context file and a
# content check can accidentally report success.
collision_home="$TEST_ROOT/homes/gemini-collision"
mkdir -p "$collision_home/GEMINI.md"
if out="$(bash "$REPO/gemini/scripts/install.macos-linux.sh" "$collision_home" 2>&1)"; then
  echo 'gemini accepted a directory where GEMINI.md must be a regular file'
  printf '%s\n' "$out"
  exit 1
fi
expect 'GEMINI.md' "$out" gemini-collision
expect 'not a regular file' "$out" gemini-collision

# A copied package has no repository-level wizard. Its guidance must not point
# at a command the package does not ship.
mkdir -p "$TEST_ROOT/standalone"
for package in codex gemini copilot; do
  cp -R "$REPO/$package" "$TEST_ROOT/standalone/$package"
  out="$(bash "$TEST_ROOT/standalone/$package/scripts/install.macos-linux.sh" "$TEST_ROOT/homes/$package-standalone")"
  expect_outcome "$package-standalone" 'TEMPLATE ONLY' "$out"
  expect 'standalone package has no persona wizard' "$out" "$package-standalone"
  reject 'Run: bash ' "$out" "$package-standalone"
done

# Reinstall over local edits, then repeat without changes. Each edited file
# must have one recoverable copy, including the final, filled persona.
host="$TEST_ROOT/local edits"
mkdir -p "$host/codex/references" "$host/codex/skills/adr" "$host/gemini/commands"
(
  cd "$SOURCE_ROOT"
  { git ls-files -z -- claude-code; git ls-files -z --others --exclude-standard -- claude-code; } |
    tar -cf - --null -T - | tar -xf - -C "$REPO"
)
printf 'fixture\n' > "$REPO/claude-code/.claude/history.jsonl"
targets=(persona.md codex/AGENTS.md codex/references/persona.md codex/skills/adr/SKILL.md gemini/GEMINI.md gemini/commands/adr.toml)
for target in "${targets[@]}"; do
  printf 'custom %s\n' "$target" > "$host/$target"
done
for pass in 1 2; do
  if [ "$pass" -eq 2 ]; then
    printf '{}\n' > "$host/.claude/settings.json"
    printf '{}\n' > "$host/gemini/settings.json"
  fi
  HOME="$host" bash "$REPO/claude-code/scripts/install.macos-linux.sh" > "$host/claude-$pass" 2>&1
  bash "$REPO/codex/scripts/install.macos-linux.sh" "$host/codex" > "$host/codex-$pass"
  bash "$REPO/gemini/scripts/install.macos-linux.sh" "$host/gemini" > "$host/gemini-$pass" 2>&1
done
for target in "${targets[@]}"; do
  copies=("$host/$target".pre-assistant-config.*)
  [ "${#copies[@]}" -eq 1 ]
  printf 'custom %s\n' "$target" | cmp - "${copies[0]}"
  if cmp -s "$host/$target" "${copies[0]}"; then exit 1; fi
done

[ ! -L "$host/.claude" ]
[ -f "$host/.claude/hooks/workflow-model-guard.sh" ]
[ ! -e "$REPO/claude-code/.claude/settings.json" ]
[ ! -e "$host/.claude/history.jsonl" ]
grep -qx '{}' "$host/.claude/settings.json"
grep -qx '{}' "$host/gemini/settings.json"
for package in claude gemini; do
  grep -q 'Review settings' "$host/$package-2"
  if grep -q 'earlier version' "$host/$package-2"; then exit 1; fi
done

# Settings kept from an earlier release still carry the fail-open guards.
old_guard="{\"hooks\":{\"PreToolUse\":[{\"hooks\":[{\"command\":\"cmd=\$(jq -r '.tool_input.command // empty')\"}]}]}}"
printf '%s\n' "$old_guard" > "$host/.claude/settings.json"
printf '%s\n' "$old_guard" > "$host/gemini/settings.json"
HOME="$host" bash "$REPO/claude-code/scripts/install.macos-linux.sh" > "$host/claude-old" 2>&1
bash "$REPO/gemini/scripts/install.macos-linux.sh" "$host/gemini" > "$host/gemini-old" 2>&1
for package in claude gemini; do
  grep -q 'earlier version' "$host/$package-old"
done
grep -qxF "$old_guard" "$host/.claude/settings.json"
printf 'source edit\n' > "$REPO/claude-code/.claude/statusline.sh"
if grep -qx 'source edit' "$host/.claude/statusline.sh"; then exit 1; fi

dev="$TEST_ROOT/development home"
HOME="$dev" bash "$REPO/claude-code/scripts/install.macos-linux.sh" --symlink > "$host/dev" 2>&1
if [ ! -L "$dev/.claude" ]; then
  # Git Bash without symlink privilege makes ln -s copy instead of link.
  echo "symlink mode did not create a link at $dev/.claude" >&2
  exit 1
fi
if HOME="$dev" bash "$REPO/claude-code/scripts/install.macos-linux.sh" > "$host/rerun" 2>&1; then
  echo 'copy mode wrote through a linked home' >&2
  exit 1
fi

# An unavailable backup destination must stop the update.
mkdir "$host/stubs"
printf '#!/bin/sh\nexit 1\n' > "$host/stubs/mktemp"
chmod +x "$host/stubs/mktemp"
printf 'keep me\n' > "$host/gemini/GEMINI.md"
if PATH="$host/stubs:$PATH" bash "$REPO/gemini/scripts/install.macos-linux.sh" "$host/gemini"; then
  echo 'installer continued after backup failure' >&2
  exit 1
fi
grep -qx 'keep me' "$host/gemini/GEMINI.md"

echo 'Installer persona outcomes pass.'
