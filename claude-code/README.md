# Claude Code package

The canon of the kit. Skills, agents, hooks, and the persona all originate here; the Codex mirror is generated from it.

## Layout

```
.claude/
  skills/               21 process skills + a /start onboarding entrypoint (see the root README catalog)
  agents/
    independent-review.md       shipped agent: independent second read, no write tools
    project-agent.template.md   how-to template for a project-specific agent role
  hooks/
    model-reminder.sh         UserPromptSubmit hook
    workflow-model-guard.sh   PreToolUse hook on Workflow
  memory-seed.example/   fictional example memories (format demo; also the sync canon)
  settings.example.json  permissions + 6 guardrail hooks + a notifier + the subagent tier default (no session model pin / theme / plugins)
  statusline.sh          model · branch · dir · context usage status line
scripts/
  install.macos-linux.sh
  install.windows.ps1
```

## Install

```bash
scripts/install.macos-linux.sh
```

```powershell
powershell -NoProfile -File .\scripts\install.windows.ps1            # Copy mode (default)
powershell -NoProfile -File .\scripts\install.windows.ps1 -Mode Symlink
```

The installer runs the persona wizard if needed and copies package assets
into `~/.claude`. It seeds a missing `settings.json` and preserves existing
settings. Before replacing a changed file, including `~/persona.md`, it prints
the location of a sibling backup with a `.pre-assistant-config.` suffix and a
unique identifier. Restore a file by copying its backup over the named target
while the client is closed.

Copy mode adds and updates files but never removes them. When a release
drops or renames a skill, agent or hook, delete the old copy from `~/.claude`
yourself, or it stays active.

### Migrating a linked installation

1. Close Claude Code. Check where `~/.claude` points and make a private
   backup of its contents outside the checkout.
2. Move the link itself to an unused name outside the checkout. Leave the
   directory it points to intact. Copy mode stops if the link is still there.
3. Run the default installer, then compare your backed-up settings with
   `~/.claude/settings.example.json`. Merge personal settings, review hooks
   and permissions, and restore only the runtime data and custom files you need.
4. Verify that `~/.claude` is a regular directory before restarting the client.
   For rollback, close the client, move the new directory aside and move the
   original link back.

For development only, `--symlink` on Bash or `-Mode Symlink` on Windows links
a fresh profile directly to the checkout. Checkout changes affect live hooks
and local state may be written inside the repo.

## Delegation

The canon states the policy in tiers and workflows
([`../docs/principles/working-with-agents.md`](../docs/principles/working-with-agents.md)).
This is how it maps onto the mechanisms Claude Code actually has.

Claude Code is the one supported tool whose config names a **tier** rather than a
version: `model: sonnet` in an agent file, and the model argument on a delegation
call, take the same vocabulary the canon uses. So for the agents this kit ships a
file for, the policy is written into config rather than only described. See
[`../adr/0012-tier-labels-over-pinned-model-slugs.md`](../adr/0012-tier-labels-over-pinned-model-slugs.md)
and [`../adr/0013-claude-review-agent.md`](../adr/0013-claude-review-agent.md).

The aliases map onto the canon's tiers like this: `haiku` and `sonnet` are the
routine tier, `opus` is the default tier. Nothing ships on the escalation tier,
because the canon treats escalation as a manual session-level switch and burst
capacity rather than something to bake into an agent file.

| Work | Mechanism | Tier | Where the tier comes from |
| --- | --- | --- | --- |
| Broad search, orientation, evidence gathering | built-in `Explore`, read-only | routine | the dispatch |
| Planning a multi-step change | built-in `Plan` | routine | the dispatch |
| Mechanical edits, fixtures, codemods | `general-purpose` | routine | the dispatch |
| Implementation inside a project's known conventions | project agent from the template, which ships `sonnet` | routine | its agent file |
| Independent read of a finished change | shipped `independent-review`, which ships `opus` | default | its agent file |
| Architecture, the verdict, the decision, hard debugging | main loop, no subagent | whatever the session is on | — |

The last column is the part that bites. The three built-ins have no agent file to
carry a `model:`, so their tier is whatever the dispatch asks for. Sending broad
search to `Explore` without naming a tier does not save anything; it runs your
current model with a narrower toolset. The two agents this kit ships a file for
are the ones whose tier holds on its own.

For everything else, `settings.example.json` sets `CLAUDE_CODE_SUBAGENT_MODEL` to
`sonnet`, so a dispatch or a `Workflow` `agent()` call that names no tier falls to
the routine tier instead of the session's model. Claude Code resolves a
subagent's model as per-call `model`, then agent frontmatter, then this variable,
then the session's model, so an explicit `opus` and the reviewer's own `opus`
still win. Per the Claude Code docs the variable does not change the built-in
`Explore` and `Plan`, and that order holds from v2.1.251; on an older build the
variable outranks the reviewer's tier. `hooks/workflow-model-guard.sh` asks
before a `Workflow` script runs when its `agent()` calls outnumber its `model:`
fields. See [`../adr/0016-subagent-default-tier-and-workflow-guard.md`](../adr/0016-subagent-default-tier-and-workflow-guard.md).

Raise a project agent's alias when that project's work carries more judgment than
its conventions cover. The shipped reviewer sits a tier above the project agent
on purpose: catching a defect is worth more than producing one cheaply.

The reviewer can use Bash for inspection. Its effective permissions depend on
your settings. For stricter isolation, remove Bash from the reviewer's tools
and supply the diff with the review request.

The canon's workflow steps are roles. They land here as:

| Role | Claude Code |
| --- | --- |
| `explore` | `Explore`, or `/codebase-map` when you want the map written down |
| `architect` | `/rfc` while options are open, `/module-design` for one interface |
| `decide` | the main loop; `/adr` records what it settles |
| `implement` | project agent |
| `review` | `independent-review`, then `/pr-review` for the classification |
| `judge` | always the main loop |

Two mechanisms the other tools do not have:

- **Fan out in one message.** Subagents dispatched together run concurrently, so
  a four-angle gather costs one round trip rather than four.
- **Worktree isolation.** The canon forbids parallel agents over overlapping
  write sets. A worktree per agent is how you lift that limit instead of obeying
  it: separate checkouts, no shared index.

What never leaves the main loop: architecture, the review verdict, security
judgment, RFC and ADR authoring, hard debugging. A subagent finding is evidence,
not a ruling.

## Customizing

- **Agents:** copy `agents/project-agent.template.md`, rename it, fill the placeholders. One agent per project defines the role you dispatch for that project's implementation work; the project's stack, conventions, and quality gate come from that repository's root `AGENTS.md`, which the agent reads instead of restating (see [`../adr/0014-agents-md-is-the-repository-contract.md`](../adr/0014-agents-md-is-the-repository-contract.md)). `agents/independent-review.md` ships ready to use and needs no per-project values; delete it if you do not want the review step delegated.
- **Memory:** replace `memory-seed.example/` with your own memories or delete it. Note it is also the sync canon for the Codex mirror — run `scripts/sync-codex-references.sh` after editing.
- **Permissions/hooks:** edit `settings.example.json` for the shipped defaults, or your local `settings.json` for machine-specific tweaks. See [`../docs/hardening.md`](../docs/hardening.md).
