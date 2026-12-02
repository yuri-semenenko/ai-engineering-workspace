# ADR-0021: A sterility guard rejects tracker keys and home-directory paths in tracked text

- **Status:** Accepted
- **Date:** 2026-12-02
- **Deciders:** Yuri Semenenko

## Context

Sterility is a hard rule in `AGENTS.md` and `CONTRIBUTING.md`: no real names
beyond the LICENSE author, no employer or client names, no private paths. It was
enforced by review alone. `.gitignore` and the write-time secret scan are
backstops for files and credentials, not for text inside a shipped example.

Two kinds of private identifier are hard to see in review and easy to see for a
pattern:

- **A tracker key.** The skills use ticket keys as examples throughout
  (`PROJ-123` in `handoff`, branch names in `pr-comment`), so a real key copied
  from day-to-day work reads exactly like a placeholder to a reviewer.
- **An absolute home-directory path**, which names a user and often a machine.

Most of what the rule forbids has no shape a pattern can match without flooding:
personal names, employers, clients, internal system names. And the tree is full
of identifiers shaped like a tracker key that are not one: `ADR-0011` and its
siblings appear more than a hundred times, alongside `UTF-8`, `SHA-256`, and the
`PROJ-123` placeholder.

## Decision

`scripts/check-sterility.sh` fails when tracked text contains a tracker key or a
home-directory path, and passes standard identifiers through a fixed allowlist:

1. **A tracker key** is a whole token: an uppercase letter, any further
   uppercase letters or digits, a hyphen, and digits, with no letter or digit
   on either side and no length limit. It passes only when the prefix is on the
   allowlist: public identifier schemes plus the kit's placeholder (`ADR`,
   `CVE`, `CWE`, `GHSA`, `ISO`, `PEP`, `PROJ`, `RFC`, `SHA`, `UTF`). The same
   key after a branch type (`feat/`, `fix/`, and the like) is checked in any
   case, so a mixed-case placeholder passes as a whole. The branch type must
   start a token, so a URL path segment is not read as a branch.
2. **A home-directory path** is `/Users/<name>`, `/home/<name>`, or
   `<drive>:\Users\<name>` with `Users` in any case and `\`, `/`, or
   JSON-escaped `\\` separators, where the name starts with a letter, digit, or
   underscore. A `<you>` or `$USER` placeholder passes.
3. **The allowlist lives in the script and grows only by public schemes.** A
   tracker project's prefix never goes on it; the fix for a real key is the
   placeholder.
4. **It runs in CI and before a commit.** `scripts/test-check-sterility.sh`
   checks the checkout first and then its fixtures. The Linux `verify` job runs
   it, and the Windows suite runs it through bash as a required check. The
   pre-commit hook runs the guard against the index (`--cached`) after the drift
   guard.
5. **It guards this repository only.** It is not shipped to users, whose own
   repositories hold tracker keys on purpose.
6. **It is bash-only, like the other guards** ([ADR-0014](./0014-agents-md-is-the-repository-contract.md)).
   It is shared with the Windows suite, not ported. It keeps to bash 3.2 and
   `git grep -E`, because the pre-commit hook also runs it under macOS's bash,
   which CI does not exercise.

## Consequences

### Positive

- A tracker key or a home-directory path in a shipped file fails CI before it
  merges, and fails the commit for contributors who enabled the hook.
- On the tree this was decided against, every key-shaped token the pattern
  matched carried an allowlisted prefix: no false positives to triage.
- The fixtures build their offending tokens at run time, so the test file passes
  the guard it tests and needs no exclusion.

### Negative

- It catches two shapes. Names, employers, clients, internal hostnames, and URLs
  still rely on review, so a green guard is not a sterility check.
- It reads tracked file content only. Commit messages, PR titles and bodies, and
  history are out of its reach.
- A new public scheme with the key shape fails until its prefix is allowlisted.
  The failure names the token and the fix.
- A real key whose prefix happens to be on the allowlist passes, and so does
  one glued to a letter or digit, which is not a whole token. A lowercase key
  in a branch name that follows another path segment, as in `origin/feat/...`,
  is not checked: that is the cost of not reading URL paths as branches.
- The pre-commit hook is opt-in, so CI is the only gate for anyone who skips it.

### Neutral

- `AGENTS.md`, `CONTRIBUTING.md`, and `README.md` now describe the pre-commit
  hook as running both guards.

## Alternatives Considered

- **Review only.** Rejected: the key shape is exactly what review reads past,
  because the kit's own examples use it.
- **A denylist of known project prefixes.** Rejected: it would publish the
  identifiers it exists to keep out, and it only catches repeats.
- **Flag every key-shaped token in any case.** Rejected: lowercase matches hit
  regex fragments and version strings. The branch-name form keeps the lowercase
  case that matters.
- **A general secret scanner in CI.** Rejected: those target credentials.
  Teaching one tracker keys means writing the same pattern plus adopting a new
  tool.
- **Ship the guard in the kit.** Rejected: users' repositories hold tracker keys
  on purpose.

## References

- `AGENTS.md` § Change policy; `CONTRIBUTING.md` § Ground rules.
- [ADR-0014](./0014-agents-md-is-the-repository-contract.md), for bash-only
  guards.
- `scripts/check-sterility.sh`; `scripts/test-check-sterility.sh`;
  `scripts/hooks/pre-commit`; `.github/workflows/ci.yml`.
