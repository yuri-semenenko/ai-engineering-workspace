#!/usr/bin/env bash
set -euo pipefail

# ADR-0021 guard: tracked text carries no tracker key and no home-directory
# path. Sterility is otherwise enforced by review; these are the two shapes a
# pattern can catch without flooding on standard identifiers.
#
#   Tracker key  a whole token: an uppercase letter, any uppercase letters or
#                digits, a hyphen, digits, with no letter or digit on either
#                side. Passes only when the prefix is in ALLOWED_PREFIXES. The
#                same key after a branch type (feat/, fix/, ...) is checked in
#                any case when the branch type starts a token, so a URL path
#                segment is not read as a branch.
#   Home path    /Users/<name>, /home/<name>, or <drive>:\Users\<name> with
#                Users in any case and \, /, or JSON-escaped \\ separators,
#                where <name> starts with a letter, digit, or underscore. A
#                <you> or $USER placeholder passes.
#
#   scripts/check-sterility.sh            # tracked files in the work tree
#   scripts/check-sterility.sh --cached   # the index; what pre-commit runs
#
# Exits 1 and lists every offender, 2 when it cannot scan. Bash-only by design,
# like the other guards (ADR-0014). It must run on macOS's bash 3.2, so no
# bash 4 features.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

case "${1:-}" in
  '') cached='' ;;
  --cached) cached='--cached' ;;
  *) echo "usage: check-sterility.sh [--cached]" >&2; exit 2 ;;
esac

# Public identifier schemes and the kit's placeholder. Add a prefix only for a
# scheme anyone can look up, never for a tracker project.
ALLOWED_PREFIXES='ADR|CVE|CWE|GHSA|ISO|PEP|PROJ|RFC|SHA|UTF'
ALLOWED_RE="^($ALLOWED_PREFIXES)\$"

# In both key patterns the token is group 2. The groups around it are the
# boundaries: they keep a fragment, such as the tail of a mixed-case branch key
# or a URL segment like docs/<name>-2xx, from counting as a key of its own.
KEY_RE='(^|[^0-9A-Za-z])([A-Z][0-9A-Z]*-[0-9]+)([^0-9A-Za-z]|$)'
BRANCH_KEY_RE='(^|[^0-9A-Za-z/._-])((feat|feature|fix|bugfix|hotfix|chore|docs|refactor|test|ci|perf|build|release)/[A-Za-z][0-9A-Za-z]*-[0-9]+)([^0-9A-Za-z]|$)'
HOME_RE='(^|[^A-Za-z0-9_.])/(Users|home)/[A-Za-z0-9_]|[A-Za-z]:[\\/]+[Uu][Ss][Ee][Rr][Ss][\\/]+[A-Za-z0-9_]'

bad=0

report() {
  printf '%s: %s\n' "$1" "$2" >&2
  bad=1
}

# Prints path:line:text for every tracked text line matching $1. No match is
# git grep's exit 1; anything above that is a failure, not a clean tree.
scan() {
  local status=0
  git grep -n -I -E ${cached:+"$cached"} -e "$1" || status=$?
  if [ "$status" -gt 1 ]; then
    echo "check-sterility: git grep failed with exit $status" >&2
    exit 2
  fi
}

# Splits a git grep line into $loc (path:line) and $text.
split_hit() {
  local path="${1%%:*}" rest="${1#*:}"
  loc="$path:${rest%%:*}"
  text="${rest#*:}"
}

# Reports every token matching $1 in $text whose prefix is not allowed. $2 is
# the regex group that holds the token, $3 the label printed with it; a fourth
# argument skips keys with no lowercase letter, which the uppercase pass has
# already reported.
check_tokens() {
  local re="$1" group="$2" label="$3" lowercase_only="${4:-}" rest="$text"
  local seen=' ' match token trail key prefix
  while [[ $rest =~ $re ]]; do
    match="${BASH_REMATCH[0]}"
    token="${BASH_REMATCH[$group]}"
    trail="${match:$(( ${#BASH_REMATCH[1]} + ${#token} ))}"
    # Resume at the boundary that ended the match: it may also start the next
    # token. A match that ended the line ends the scan, since an earlier copy
    # of its text need not have matched.
    if [ -n "$trail" ]; then
      rest="$trail${rest#*"$match"}"
    else
      rest=''
    fi
    case "$seen" in *" $token "*) continue ;; esac
    seen="$seen$token "
    key="${token##*/}"
    prefix="$(printf '%s' "${key%%-*}" | tr '[:lower:]' '[:upper:]')"
    if [[ $prefix =~ $ALLOWED_RE ]]; then continue; fi
    if [ -n "$lowercase_only" ] && ! [[ $key =~ [[:lower:]] ]]; then continue; fi
    report "$loc" "$label $token"
  done
}

hits="$(scan "$KEY_RE")"
while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  split_hit "$hit"
  check_tokens "$KEY_RE" 2 "tracker key"
done <<< "$hits"

hits="$(scan "$BRANCH_KEY_RE")"
while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  split_hit "$hit"
  check_tokens "$BRANCH_KEY_RE" 2 "tracker key in a branch name" lowercase-only
done <<< "$hits"

hits="$(scan "$HOME_RE")"
while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  split_hit "$hit"
  if [[ $text =~ $HOME_RE ]]; then
    report "$loc" "home-directory path ${BASH_REMATCH[0]}"
  else
    report "$loc" "home-directory path"
  fi
done <<< "$hits"

if [ "$bad" -ne 0 ]; then
  echo "Tracked text must not carry a real tracker key or a home-directory path." >&2
  echo "Use the PROJ-123 placeholder or a fictional value. For a public identifier" >&2
  echo "scheme, add its prefix to ALLOWED_PREFIXES here. See adr/0021-sterility-guard.md." >&2
  exit 1
fi

echo "Sterility guard: no tracker keys outside the allowlist, no home-directory paths."
