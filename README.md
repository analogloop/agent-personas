# agent-personas

A portable, domain-agnostic framework for agentic workflows, including base personas for researching, planning, implementing, and reviewing, plus extensibility patterns for importing external skill packs and customizing any workspace.

Each persona takes a Brooklyn Nine-Nine handle so the role carries a concrete working habit instead of generic assistant tone ([why](GUIDE.md#why-a-character)). Every persona operates as a seasoned specialist in its craft.

## The roster

| Persona      | Role                                                                                                               | Writes                                                       | Edits deliverables? |
| ------------ | ------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------ | ------------------- |
| **Kevin**    | Researches & optionally codifies. Market/technical deep dives, counterarguments, plus new skills or local personas | `docs/research/`, new skills or local personas in `.agents/` | no                  |
| **Santiago** | Plans. Presses on the _why_, checks dependencies, scopes outcomes, writes specs                                    | `docs/specs/`                                                | no                  |
| **Jake**     | Implements. Builds or refines work and proves it against real gates                                                | workspace deliverables, existing skills & personas           | **yes**             |
| **Holt**     | Reviews. Runs the spec gate, ranked multi-lens review, and Definition of Done checks                               | `docs/reviews/`                                              | no                  |

Only Jake touches workspace deliverables or modifies existing skills and personas. Kevin runs primary-source research (and optionally authors brand-new skills or local personas), Santiago scopes planned work (and hands deep unknowns like market research to Kevin under the same slug), and Holt closes the loop with independent review.

## Install

Run from your workspace root:

```bash
curl -fsSL https://raw.githubusercontent.com/analogloop/agent-personas/main/install.sh | sh
```

By default, `install.sh` installs the four personas, their dispatch commands, three universal workflow skills (`ticket-writing`, `spec-driven-development`, `mermaid-diagrams`), and starter templates (including `.agents/templates/docs-index.sh` to auto-generate `docs/INDEX.md`) into `.agents/`, then links `.claude/` (or `.cursor/`).

Add domain skill packs from external repositories with `--pack` and `--from`:

```bash
install.sh --pack software                                                    # default source: analogloop/agent-skill-packs
install.sh --from git@github.com:org/private-packs.git --pack writing         # private pack repo over SSH
install.sh --from owner/community-packs --pack hardware --pack-ref v1.0       # pinned tag or branch
install.sh --from ../my-skill-packs --pack ops                                # local pack directory
install.sh --from git@github.com:org/private-packs.git --pack none            # unregister a pack source
install.sh --vendor cursor|none                                               # choose or skip vendor symlinks
install.sh --personas reviewer,planner                                        # install a subset (character names work too)
install.sh --check                                                            # report drift across base and all pack sources
```

`install.sh` records `.agents/.personas-version` and `.agents/.personas-sources`. Re-running upgrades untouched files across the base framework and every configured pack source while preserving local edits unless you pass `--force`.

Manual setup works the same way: copy `personas/`, `commands/`, and `skills/` (plus any `skills/<name>/` folders from an external pack repo) into `.agents/`, then commit relative symlinks into your harness directory (`ln -s ../../.agents/personas/reviewer.md .claude/agents/reviewer.md`).

## Configure your workspace

`install.sh` copies [`templates/profile.md`](templates/profile.md) to `.agents/profile.md` on first run. Fill in your verification gates, domain lenses, artifact paths, spec-worthy triggers, and known hazards. Without a profile, personas infer whatever checks exist in the workspace and report unverified items explicitly.

## Extend with skills and external packs

Base personas load domain standards at runtime rather than baking them into prompts.

- **Universal skills (`skills/`).** `ticket-writing`, `spec-driven-development`, and `mermaid-diagrams` ship with the base framework.
- **External pack repositories (`--pack` / `--from`).** `--pack software` pulls `clean-code`, `security-expert`, and `commit-conventions` from [`analogloop/agent-skill-packs`](https://github.com/analogloop/agent-skill-packs) by default. Point `--from` at any public (`owner/repo`), private (`git@github.com:...`), or local repository implementing the Pack Repo Contract ([GUIDE §4](GUIDE.md#external-pack-repos)). Treat external packs as executable instructions: trust the source repo and pin `--pack-ref <tag>` when stability matters.
- **Custom workspace lenses.** Copy [`templates/skill/`](templates/skill/) to `.agents/skills/<your-rubric>/` and wire it into `.agents/profile.md`'s **Lenses** table, or ask `/kevin` to research primary canon and codify one for you ([GUIDE §4](GUIDE.md#4-skills-and-external-pack-repos)).
- **Role extensions and local personas.** Add per-role overrides in `.agents/profile.md` or `.agents/personas/<role>.ext.md`, or add a workspace-local persona under `.agents/personas/` when a role needs its own write scope ([GUIDE §3](GUIDE.md#extending-and-adding-personas)).
- **Personal skills across workspaces.** Store user-scoped preferences (such as a personal writing voice) in a private pack repository or in your global harness config (`~/.claude/skills/`, `~/.gemini/config/skills/`) so personal style never pollutes shared team repos.

### Codifying skills and local personas with Kevin

Use `/kevin` for standalone research first, or ask him to turn vetted standards into a new workspace skill or local persona (then run `/holt` to review the output before adding it to `.agents/profile.md`):

```text
/kevin Research mid-market clinic scheduling software — where do incumbents lose deals, and what is the strongest case against entering?
/kevin Pull ISO 13485 supplier-audit standards and codify a new workspace skill at .agents/skills/supplier-audit/
/kevin We need a dedicated compliance-auditor persona with its own docs/audits/ write scope — vet the three-question bar and codify it locally
```

## Verify this repository

```bash
sh tests/test-install.sh
sh tests/test-docs.sh
```

Run `LIVE=1 sh tests/test-install.sh` to include a live fetch test against `analogloop/agent-skill-packs`.

## Deliberately omitted

- **Hard-coded domain rules inside base personas.** Craft, safety, and method standards belong in skills and `.agents/profile.md`.
- **Mandatory specs.** Set `Specs: none` in `.agents/profile.md` to skip spec files while keeping the _why_ check.
- **Built-in orchestrators or state machines.** Handoffs stay plain markdown files linked by a shared kebab-case slug, and you stay the scheduler.

## Guide

Read [GUIDE.md](GUIDE.md) for the authority chain, persona anatomy, handoff rules, universal ranked ladder, Pack Repo Contract, and harness mapping.

## License

MIT.
