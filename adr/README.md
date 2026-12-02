# Architecture Decision Records

This repository ships an `adr` skill. It would be a poor advertisement for the
skill if the repo recorded none of its own decisions. These ADRs capture the
non-obvious architectural choices behind the kit, for the contributor who later
asks "why is it built this way?"

They follow the format described in
[`docs/principles/documents.md`](../docs/principles/documents.md). ADRs are
immutable once accepted: a changed decision is a new ADR that supersedes the old
one, not an edit here.

| ADR | Decision | Status |
| --- | --- | --- |
| [0001](./0001-single-canon-with-generated-mirrors.md) | One canon with generated, drift-guarded mirrors instead of hand-maintaining each tool | Accepted |
| [0002](./0002-commit-mirrors-instead-of-generating-at-install.md) | Commit the mirrors rather than generating them at install time | Accepted |
| [0003](./0003-persona-discipline-and-seniority-axes.md) | Persona identity layer gains discipline and seniority axes; methodology canon stays fixed | Accepted |
| [0004](./0004-persona-workflow-axis.md) | Persona identity layer gains a workflow axis, shaping the recommended-skills view only | Accepted |
| [0005](./0005-start-entrypoint.md) | A thin `/start` onboarding entrypoint per tool, wrapping the central persona wizard | Accepted |
| [0006](./0006-module-design-skill.md) | A `module-design` skill across all four tools; decline the context-document model | Accepted |
| [0007](./0007-codebase-map-skill.md) | A `codebase-map` skill across all four tools for fast orientation in unfamiliar code | Accepted |
| [0008](./0008-research-skill.md) | A `research` skill across all four tools for evidence-backed technical decisions | Accepted |
| [0009](./0009-migration-plan-skill.md) | A `migration-plan` skill across all four tools for safe incremental migrations | Accepted |
| [0010](./0010-tiered-delegation-in-skills.md) | Operationalize tiered delegation inside the skills: cheap subagents gather, the main loop judges | Accepted |
| [0011](./0011-declared-review-orchestration.md) | Declared, repeatable gather/judge sequence for the review skills (`pr-review`, formerly `pr-classify`, and `pr-recheck`) | Accepted |
| [0012](./0012-tier-labels-over-pinned-model-slugs.md) | Delegation policy is tier labels plus named workflows; tier aliases may be committed, version slugs may not | Accepted |
| [0013](./0013-claude-review-agent.md) | Claude Code ships one tier-keyed review agent; no gather agent, because the platform already has one | Accepted |
| [0014](./0014-agents-md-is-the-repository-contract.md) | A repository's root `AGENTS.md` is the tool-agnostic repository contract; `CLAUDE.md` only imports it | Accepted |
| [0015](./0015-codex-skills-carry-canon-names.md) | Codex skills carry the canon name wherever a canon skill exists; a Codex-only name only where it does not | Accepted |
| [0016](./0016-subagent-default-tier-and-workflow-guard.md) | Claude Code subagents default to the routine tier, and a `Workflow` hook asks when a scripted fan-out leaves calls without a tier | Accepted; its dependency-free parsing superseded by [0018](./0018-workflow-guard-decodes-with-jq.md) |
| [0017](./0017-handoff-skill.md) | A `handoff` skill across all four tools, carrying one work stream across a fresh context in a file outside every repository | Accepted; its `<repo>` folder name superseded by [0019](./0019-handoff-key-is-repository-identity.md) |
| [0018](./0018-workflow-guard-decodes-with-jq.md) | The `Workflow` guard decodes its event with `jq` and asks, naming the reason, whenever it cannot read the script that will run | Accepted |
| [0019](./0019-handoff-key-is-repository-identity.md) | Handoff folders are keyed by the directory name plus a hash of the repository's `origin` (or main checkout path), and a write checks ownership before overwriting | Accepted; its unconditional ownership exemption superseded by [0020](./0020-handoff-ownership-on-every-write-resume-and-close.md) |
| [0020](./0020-handoff-ownership-on-every-write-resume-and-close.md) | Handoff ownership is checked on every overwrite, with the resumed-or-written exemption only for a matching `Repo`, flagged on resume, and required before close deletes anything | Accepted |
| [0021](./0021-sterility-guard.md) | A repository-only guard rejects tracker keys outside an allowlist of public schemes and home-directory paths in tracked text, in CI and the pre-commit hook | Accepted |

For a standalone example of the format applied to a fictional decision, see
[`examples/adr-sample.md`](../examples/adr-sample.md).
