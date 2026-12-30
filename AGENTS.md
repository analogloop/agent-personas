# Repository rules

This repository holds the canonical source for `agent-personas` (`personas/`, `commands/`, `skills/`, `templates/`, `tests/`, and `install.sh`).

## Repo invariants

- Keep base personas domain-agnostic; domain standards belong in external pack repositories or a workspace's `.agents/profile.md`.
- When adding or renaming personas, commands, or default skills, update `install.sh`, `GUIDE.md`, and `README.md` together.
- Keep `install.sh`, `templates/docs-index.sh`, and `tests/test-install.sh` POSIX `sh`-compatible (`set -eu`).
