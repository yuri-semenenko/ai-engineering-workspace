#!/usr/bin/env bash
# Run only shipped guard commands. Tool input is inert JSON on stdin.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/empty" "$tmp/broken" "$tmp/default" "$tmp/feature" "$tmp/detached"
printf '#!%s\nexit 127\n' "$BASH" > "$tmp/broken/jq"
chmod +x "$tmp/broken/jq"
git -C "$tmp/default" init -q -b main
# A commit off the default branch must pass: on a feature branch, and on a
# detached HEAD, where there is no branch to protect.
git -C "$tmp/feature" init -q -b feature
git -C "$tmp/detached" init -q -b main
git -C "$tmp/detached" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false \
  commit -q --allow-empty -m fixture
git -C "$tmp/detached" switch -q --detach

check() {
  local mode="$1" payload="$2" expected="$3" repo="${4:-$tmp/default}" search="$PATH" out
  case "$mode" in
    absent) search="$tmp/empty" ;;
    broken) search="$tmp/broken:$PATH" ;;
  esac
  out="$(cd "$repo" && printf '%s' "$payload" | PATH="$search" "$BASH" -c "$command")"
  if [ "$expected" = quiet ]; then
    [ -z "$out" ] || { echo "$name ($mode): unexpected decision" >&2; exit 1; }
  else
    printf '%s' "$out" | jq -se --arg decision "$expected" '
      length == 1 and (.[0] |
        if $decision == "ask" then
          .hookSpecificOutput.hookEventName == "PreToolUse" and
          .hookSpecificOutput.permissionDecision == "ask"
        else .decision == "deny" end)' >/dev/null ||
      { echo "$name ($mode): expected $expected" >&2; exit 1; }
  fi
}

for file in claude-code/.claude/settings.example.json gemini/settings.example.json; do
  case "$file" in
    claude*) decision=ask; names='branch guard|secret scan|path guard' ;;
    gemini*) decision=deny; names='command-guard|secret-scan|protected-file-guard' ;;
  esac
  while IFS= read -r name; do
    command="$(jq -erj --arg name "$name" '
      [(.hooks.PreToolUse // .hooks.BeforeTool)[] | .hooks[] |
        select((.statusMessage // .name) == $name) | .command] |
      if length == 1 then .[0] else error("missing or duplicate hook") end' "$file")"
    case "$name" in
      *secret*) safe='{"tool_input":{"content":"sample"}}'; flagged='{"tool_input":{"content":"-----BEGIN TEST PRIVATE KEY-----"}}' ;;
      *path*|protected*) safe='{"tool_input":{"file_path":".env.example"}}'; flagged='{"tool_input":{"file_path":"config\\.env"}}' ;;
      *) safe='{"tool_input":{"command":"git status"}}'; flagged='{"tool_input":{"command":"git commit -m example"}}' ;;
    esac
    check normal "$safe" quiet
    check normal "$flagged" "$decision"
    check invalid '{' "$decision"
    check missing '{}' "$decision"
    check absent "$safe" "$decision"
    check broken "$safe" "$decision"
    case "$name" in
      'branch guard'|command-guard)
        check normal "$flagged" quiet "$tmp/feature"
        check normal "$flagged" quiet "$tmp/detached"
        ;;
    esac
    if [ "$name" = command-guard ]; then
      check normal '{"tool_input":{"command":"npm publish"}}' deny
    fi
    echo "ok - $name"
  done < <(printf '%s\n' "$names" | tr '|' '\n')
done

# Global settings must leave project execution and Git mutations to the user.
jq -e '
  (.permissions.ask | index("Bash(git commit:*)") != null) and
  (.permissions.allow | all(.[];
    . == "Bash(npm --version)" or . == "Bash(npm -v)" or
    (test("^Bash[(](npm |npx|tsc|vitest|eslint|prettier|git (add|switch|commit|fetch))") | not)))
' claude-code/.claude/settings.example.json >/dev/null
for file in claude-code/.claude/settings.example.json gemini/settings.example.json; do
  jq -e 'all(.hooks[][] .hooks[].command; contains("prettier") | not)' "$file" >/dev/null
done
