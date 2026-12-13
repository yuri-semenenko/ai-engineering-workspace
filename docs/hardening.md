# Hardening

The Claude Code and Gemini CLI installers seed settings on first use and
preserve existing settings. Review the effective permissions and hooks in
each client before opening an unfamiliar project.

## Upgrading an existing installation

1. Close the client and make a private backup outside the checkout. For a
   linked Claude profile, follow the [link migration steps](../claude-code/README.md#migrating-a-linked-installation)
   before reinstalling.
2. Run the installer from a reviewed revision. Codex, Claude and Gemini print
   the path of a sibling backup before replacing a changed managed file.
   Copilot keeps its existing `.pre-copilot-config.` convention. Keep these
   copies private and outside version control.
3. Compare existing settings locally with [Claude's template](../claude-code/.claude/settings.example.json)
   or [Gemini's template](../gemini/settings.example.json). A byte difference
   triggers a reminder even for formatting changes. Merge the new guard
   commands and permission rules, preserve user-specific keys and remove old
   automatic formatting hooks. Review project overrides too.
4. Verify Bash and jq, restart the client and check its active settings. If a
   file needs to be restored, close the client and copy the saved original
   over that file. Keep the backup until you verify the result.

## Permission model

Claude's example allows selected inspection commands, including Git status,
diffs, GitHub reads, search tools and version checks. It asks for confirmation
for Git commits, staging, branch switches, npm installation, project scripts,
npx and common project binaries. It denies selected destructive operations,
history rewrites, publishing and merging. See the template for exact patterns.
These rules match command text. A restricted environment is still important for
untrusted repositories. Only enable automatic formatting in a trusted project
after reviewing its formatter, plugins and configuration.

## Hooks

| Event | Hook | What it does |
| --- | --- | --- |
| `UserPromptSubmit` | model-reminder | On `/rfc` or `/adr`, reminds you to confirm the session is on your top reasoning tier. |
| `SessionStart` (clear/compact) | guardrail re-assert | Re-injects the core persona rules after `/clear` or context compaction so they survive summarization. `PostCompact` cannot add context, so the hook runs on the session that starts after either one. |
| `PreToolUse` (Bash) | branch guard | If a `git commit` runs on the default branch, prompts to create a feature branch first. |
| `PreToolUse` (Write/Edit) | secret scan | Blocks-to-ask when a write contains a private-key header or an AWS/GitHub/Slack token pattern. |
| `PreToolUse` (Write/Edit) | path guard | Prompts before editing `.env`, `*.pem`/`*.key`, or lockfiles (allows `.env.example` and friends). |
| `PreToolUse` (Workflow) | workflow model tiers | Prompts when the `Workflow` script that will run has more `agent()` calls than `model` fields, so no scripted subagent silently takes a default tier. It reads `scriptPath` before the inline `script`, and prompts with the reason when it cannot read the script ([ADR-0016](../adr/0016-subagent-default-tier-and-workflow-guard.md), [ADR-0018](../adr/0018-workflow-guard-decodes-with-jq.md)). |

If jq cannot read the event, Claude's command, file, secret and Workflow
checks request confirmation. Gemini's three checks deny the guarded operation.
A shell that cannot start the hooks needs separate attention. Install Bash
and jq, then use `bash scripts/test-guard-decisions.sh` from the repo root
to exercise the shipped examples. These tests run synthetic events and do
not read your profile. The optional macOS notification uses `osascript`.

## Repository checks

Review `scripts/hooks/pre-commit` before enabling it for this clone with
`git config core.hooksPath scripts/hooks`. It checks mirror drift and staged
sterility. CI also scans the checked-out Git history with Gitleaks and
redacts matches. When upgrading Gitleaks, verify the Linux x64 archive
digest against the official release and update both the version and checksum
in `.github/workflows/ci.yml`. Report security issues through the
[private channel](../SECURITY.md).

## Codex and Copilot guardrails

- **Codex** puts the hard rules in the global `$CODEX_HOME/AGENTS.md` installed from `codex/AGENTS.md`, which loads every session (references and skills are read on demand). Git guardrails and the "verify before claiming done" rule live there. A repository's own root `AGENTS.md` is a different file with a different scope — see [`../adr/0014-agents-md-is-the-repository-contract.md`](../adr/0014-agents-md-is-the-repository-contract.md).
- **Copilot** assumes a locked-down corporate laptop: Markdown-only, copy-only, no hooks or automation. Its instruction files tell the assistant not to bypass execution policy, install tools, configure MCP servers, or exfiltrate data.
