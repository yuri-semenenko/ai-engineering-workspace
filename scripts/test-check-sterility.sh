#!/usr/bin/env bash
set -euo pipefail

# Regression coverage for the sterility guard (ADR-0021). The production check
# runs first; each case then runs in a fresh temporary Git repository so only
# the fixture under test is scanned. Offending tokens are assembled at run time
# (printf '%s-%s' ...) so this file stays clean under the guard it tests.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Keep the production check in the test entrypoint: CI callers validate the
# actual checkout before the isolated regression fixtures below.
bash "$SCRIPT_DIR/check-sterility.sh"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
# A fixture without its own repository must not find one further up.
export GIT_CEILING_DIRECTORIES="$tmp_dir"

failures=0
cases=0
repo=''
output=''

new_repo() {
  cases=$((cases + 1))
  repo="$tmp_dir/$cases"
  mkdir -p "$repo/scripts"
  cp "$SCRIPT_DIR/check-sterility.sh" "$repo/scripts/"
  git -C "$repo" init -q
  git -C "$repo" add scripts/check-sterility.sh
}

# put <path> <line>: write the file and stage it.
put() {
  mkdir -p "$repo/$(dirname "$1")"
  printf '%s\n' "$2" > "$repo/$1"
  git -C "$repo" add "$1"
}

fail() {
  printf 'FAIL: %s\n%s\n' "$1" "$output" >&2
  failures=$((failures + 1))
}

# expect <name> <exit> <text the output must contain, or ''> [guard args]
expect() {
  local name="$1" want_status="$2" want_text="$3" status
  shift 3
  set +e
  output="$(bash "$repo/scripts/check-sterility.sh" "$@" 2>&1)"
  status=$?
  set -e
  if [ "$status" -ne "$want_status" ]; then
    fail "$name: expected exit $want_status, got $status"
  elif [ -n "$want_text" ] && [[ $output != *"$want_text"* ]]; then
    fail "$name: output lacks '$want_text'"
  fi
}

key="$(printf '%s-%s' ABC 123)"
lower_key="$(printf '%s-%s' abc 42)"
short_key="$(printf '%s-%s' Q 123)"
long_key="$(printf '%s-%s' ABCDEFGHIJK 123)"
long_lower_key="$(printf '%s-%s' abcdefghijk 7)"
# Two literal backslashes: a Windows separator as JSON escapes it.
bs2='\\'

new_repo
put docs/standards.md 'ADR-0011, UTF-8, SHA-256, ISO-8601, CVE-2024-1234, RFC-9110, PROJ-123'
put docs/branches.md 'feat/PROJ-123-x, feat/proj-123-x, and feat/pROJ-123-example'
put docs/urls.md 'https://example.com/docs/http-2xx and https://example.com/docs/http-2/'
put docs/paths.md 'https://example.com/home/alice, /Users/<you>, C:\Users\<you>, C:\users\<you>, /home/$USER/src'
put docs/settings.json '{"cwd": "C:\\Users\\<you>\\src"}'
expect allowlisted-and-placeholders 0 ''

new_repo
put docs/branches.md 'git switch -c feat/proj-123/docs/http-2'
expect branch-key-then-path 0 ''

new_repo
put docs/keys.md ' PROJ-1A-2 PROJ-1'
expect key-copy-glued-then-line-end 0 ''

new_repo
put notes.md "see $key in the tracker"
expect uppercase-key 1 "tracker key $key"

new_repo
put notes.md "$key opens the line"
expect key-at-line-start 1 "tracker key $key"

new_repo
put notes.md "see $short_key and $long_key"
expect prefix-lengths 1 "tracker key $short_key"
if [[ $output != *"tracker key $long_key"* ]]; then
  fail "prefix-lengths: an eleven-character prefix must be reported"
fi

new_repo
put notes.md "git switch -c feat/$lower_key-thing"
expect lowercase-branch-key 1 "tracker key in a branch name feat/$lower_key"

new_repo
put notes.md "git switch -c feat/$long_lower_key-thing"
expect lowercase-branch-long-prefix 1 "tracker key in a branch name feat/$long_lower_key"

new_repo
put notes.md "feat/$key-thing, then $key again"
expect key-reported-once 1 "tracker key $key"
if [ "$(printf '%s\n' "$output" | grep -c ': tracker key ')" -ne 1 ]; then
  fail "key-reported-once: one key on one line must be reported once"
fi

new_repo
put notes.md "$(printf 'cd /%s/%s/src' Users alice)"
expect macos-home 1 'home-directory path'

new_repo
put notes.md "$(printf 'cd /%s/%s/src' home alice)"
expect linux-home 1 'home-directory path'

new_repo
put notes.md "$(printf 'cd /%s/%s/src' home _example)"
expect linux-home-underscore 1 'home-directory path'

new_repo
put notes.md "$(printf 'cd %s:\\%s\\%s\\src' C Users alice)"
expect windows-home 1 'home-directory path'

new_repo
put notes.md "$(printf 'cd %s:\\%s\\%s\\src' C users example)"
expect windows-home-lowercase 1 'home-directory path'

new_repo
put settings.json "{\"cwd\": \"C:${bs2}Users${bs2}alice${bs2}src\"}"
expect windows-home-json-escaped 1 'home-directory path'

new_repo
printf 'see %s\n' "$key" > "$repo/untracked.md"
expect untracked-file-ignored 0 ''

new_repo
put notes.md 'clean'
printf 'see %s\n' "$key" > "$repo/notes.md"
expect worktree-only-key 1 "tracker key $key"
expect worktree-only-key-cached 0 '' --cached
git -C "$repo" add notes.md
printf 'clean\n' > "$repo/notes.md"
expect staged-only-key-cached 1 "tracker key $key" --cached
expect staged-only-key 0 ''

new_repo
expect unknown-argument 2 'usage' --all

cases=$((cases + 1))
mkdir -p "$tmp_dir/no-repo/scripts"
cp "$SCRIPT_DIR/check-sterility.sh" "$tmp_dir/no-repo/scripts/"
repo="$tmp_dir/no-repo"
expect no-repository-fails-closed 2 'git grep failed'

if [ "$failures" -ne 0 ]; then
  echo "check-sterility: $failures fixture failure(s)." >&2
  exit 1
fi

echo "check-sterility: production checkout plus $cases fixture repositories pass."
