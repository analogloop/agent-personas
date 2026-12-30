# Workspace profile

**Domain / Craft**: Portable, domain-agnostic agent persona framework, POSIX `sh` installer, and universal workflow skills (`analogloop/agent-personas`)
**Authority**: `AGENTS.md` (symlinked at `CLAUDE.md`) wins on any conflict
**Default branch / root**: `main`

## Paths

| What | Where |
|---|---|
| Research briefs | `docs/research/` |
| Specs / plans | `docs/specs/` |
| Reviews | `docs/reviews/` |
| Universal skills | `skills/` |
| Locked / generated artifacts (never hand-edited) | none |
| House rules | `AGENTS.md` (`CLAUDE.md` symlink) |
| Tickets / backlog | none |
| Ticket prefix | none |

## Verification gates: run these and report real output

| Gate | Command or check | When |
|---|---|---|
| installer suite & POSIX check | `sh tests/test-install.sh` | always |
| docs, links, & repo invariants | `sh tests/test-docs.sh` | always |
| shellcheck lint | `shellcheck install.sh templates/docs-index.sh tests/test-install.sh tests/test-docs.sh` | CI / when `shellcheck` is installed (`manual` if absent locally) |
| live external pack fetch | `LIVE=1 sh tests/test-install.sh` | `manual` (requires network access to `analogloop/agent-skill-packs`) |

## Lenses

| Lens | Skill | Primary for |
|---|---|---|
| work definition | `ticket-writing` | before any spec, whenever defining a task |
| spec discipline | `spec-driven-development` | always, first |
| visual communication | `mermaid-diagrams` | flows, sequences, state transitions, and handoffs |

## Spec-worthy here

- Adding, removing, or renaming a persona, command, or universal skill
- Changing `install.sh` CLI flags, transport rules, state files (`.personas-sources`), or symlink layout
- Changing the Pack Repo Contract (`packs/<pack>/skills/<skill>/`) or authority chain (`GUIDE.md` §1)
- Changing write scopes or handoff contracts across personas

**Not spec-worthy**: typo fixes, prose tightening that preserves contracts, adding test cases for existing behavior, or routine CI tweaks.

## Hazards: what actually bites here

- **Domain or style leakage into base personas:** baking software-only jargon or opt-in writing-skill layouts (`"Today, we cover:"`, `"Mode-2"`) into `personas/*.md` violates `AGENTS.md` and breaks non-editorial workspaces.
- **Broken downstream paths in personas:** referencing repo-root paths (`templates/skill/`, `GUIDE.md`) instead of installed `.agents/templates/skill/` (with inline fallback) breaks downstream `install.sh` workspaces.
- **Shell injection and path traversal in `install.sh`:** `--from`, `--pack-ref`, `--ref`, and `--pack` (from CLI or committed `.agents/.personas-sources`) must reject leading `-`, `..`, and `/` before touching `git` or the filesystem, and `git clone` must always pass `--` before positional args.
- **POSIX bashisms:** `install.sh`, `templates/docs-index.sh`, and `tests/test-install.sh` must run cleanly on both macOS `/bin/sh` and Linux `dash` (`set -eu`, zero `local`, `[[`, arrays, or process substitution).
- **Cross-doc drift:** changing personas, flags, or handoffs without updating `install.sh`, `GUIDE.md`, `README.md`, and `templates/profile.md` together.

## Definition of done

- `sh tests/test-install.sh` passes with 0 failures.
- `sh tests/test-docs.sh` passes with 0 failures.
- Active spec `Status` and `Date` match reality (when spec-worthy).

## Cannot be verified from here

- Live network fetches against `analogloop/agent-skill-packs` and private SSH `analogloop/agent-skill-packs-private` inside network-restricted sandboxes (run `LIVE=1 sh tests/test-install.sh` outside sandbox).
- `shellcheck` on machines where `shellcheck` is not installed locally (enforced in GitHub Actions CI).
