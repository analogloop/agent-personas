#!/bin/sh
# Documentation, link, symlink, and repository invariant checks for agent-personas.
# Requires POSIX sh and python3 (standard library only).

set -eu

REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$REPO_ROOT"

PASS=0
FAIL=0

ok() {
  PASS=$((PASS + 1))
  printf 'PASS  %s\n' "$1"
}

fail() {
  FAIL=$((FAIL + 1))
  printf 'FAIL  %s\n' "$1" >&2
}

# 1. CLAUDE.md -> AGENTS.md symlink
if [ -L "CLAUDE.md" ] && [ "$(readlink CLAUDE.md)" = "AGENTS.md" ] && [ -f "AGENTS.md" ]; then
  ok "1. CLAUDE.md -> AGENTS.md symlink intact"
else
  fail "1. CLAUDE.md -> AGENTS.md symlink missing or broken"
fi

# 2. Every persona and command is wired into install.sh
if python3 - "$REPO_ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
with open(os.path.join(root, "install.sh"), encoding="utf-8") as f:
    inst = f.read()

personas = sorted(
    os.path.splitext(p)[0]
    for p in os.listdir(os.path.join(root, "personas"))
    if p.endswith(".md")
)
commands = sorted(
    os.path.splitext(c)[0]
    for c in os.listdir(os.path.join(root, "commands"))
    if c.endswith(".md")
)

errors = []
for p in personas:
    if not re.search(rf'\b{re.escape(p)}\b', inst):
        errors.append(f"persona '{p}' not referenced in install.sh")
for c in commands:
    if not re.search(rf'\b{re.escape(c)}\b', inst):
        errors.append(f"command '{c}' not referenced in install.sh")

if len(personas) != len(commands):
    errors.append(f"persona count ({len(personas)}) != command count ({len(commands)})")

if errors:
    for e in errors:
        print(" ", e, file=sys.stderr)
    sys.exit(1)
PY
then
  ok "2. All personas and commands registered in install.sh"
else
  fail "2. Persona/command registration drift in install.sh"
fi

# 3. Markdown local links and #anchors across all repo markdown files
if python3 - "$REPO_ROOT" <<'PY'
import os, re, sys

root = sys.argv[1]
md_files = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in (".git",)]
    for fn in filenames:
        if fn.endswith(".md"):
            md_files.append(os.path.join(dirpath, fn))

def heading_slugs(path):
    slugs = set()
    counts = {}
    in_fence = False
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.strip().startswith("```"):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            m = re.match(r'^#{1,6}\s+(.*)$', line)
            if not m:
                continue
            text = re.sub(r'[`*_]', '', m.group(1)).strip().lower()
            slug = re.sub(r'[^a-z0-9\s-]', '', text)
            slug = re.sub(r'\s+', '-', slug).strip('-')
            n = counts.get(slug, 0)
            counts[slug] = n + 1
            slugs.add(slug if n == 0 else f"{slug}-{n}")
    return slugs

link_re = re.compile(r'\[[^\]]+\]\(([^)\s]+)\)')
errors = []
checked = 0

for path in sorted(md_files):
    in_fence = False
    with open(path, encoding="utf-8") as f:
        for lineno, line in enumerate(f, 1):
            if line.strip().startswith("```"):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            for match in link_re.finditer(line):
                target = match.group(1)
                if target.startswith(("http://", "https://", "mailto:", "file://")):
                    continue
                checked += 1
                if "#" in target:
                    rel, anchor = target.split("#", 1)
                else:
                    rel, anchor = target, None
                dest = path if not rel else os.path.normpath(os.path.join(os.path.dirname(path), rel))
                if not os.path.exists(dest):
                    errors.append(f"{os.path.relpath(path, root)}:{lineno}: broken path '{target}'")
                elif anchor and os.path.isfile(dest):
                    if anchor not in heading_slugs(dest):
                        errors.append(f"{os.path.relpath(path, root)}:{lineno}: broken anchor '#{anchor}' in '{target}'")

if errors:
    for e in errors:
        print(" ", e, file=sys.stderr)
    sys.exit(1)
PY
then
  ok "3. All local markdown links and #anchors valid"
else
  fail "3. Broken markdown link or anchor"
fi

# 4. Forbidden / stale patterns across live repository files
if python3 - "$REPO_ROOT" <<'PY'
import os, re, sys

root = sys.argv[1]
patterns = [
    ("wetinker", re.compile(r'wetinker', re.I)),
    ("claude-plugin", re.compile(r'claude-plugin|marketplace\.json|plugin\.json|/plugin\s', re.I)),
    (".agents/local", re.compile(r'\.agents/local|--local\b')),
    ("bundled skill-packs/", re.compile(r'(?<![a-z-])skill-packs/')),
    ("examples/ reference", re.compile(r'examples/')),
    ("senior title", re.compile(r'\bsenior\b', re.I)),
]

errors = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in (".git", "docs", "tests")]
    for fn in filenames:
        path = os.path.join(dirpath, fn)
        if os.path.islink(path):
            continue
        if not (fn.endswith((".md", ".sh", ".yml", ".yaml")) or fn in ("LICENSE", ".gitignore")):
            continue
        with open(path, encoding="utf-8", errors="ignore") as f:
            for lineno, line in enumerate(f, 1):
                for label, rx in patterns:
                    if rx.search(line):
                        errors.append(f"{os.path.relpath(path, root)}:{lineno}: stale {label}: {line.strip()}")

if errors:
    for e in errors:
        print(" ", e, file=sys.stderr)
    sys.exit(1)
PY
then
  ok "4. Zero stale references (wetinker, claude-plugin, .agents/local, skill-packs/, examples/, senior)"
else
  fail "4. Stale reference found"
fi

# 5. No leftover removed directories with content
if [ ! -e "skill-packs" ] && [ ! -e ".claude-plugin" ] && [ ! -e ".agents/local" ]; then
  ok "5. Removed directories (skill-packs, .claude-plugin, .agents/local) absent"
else
  fail "5. Removed directory still present"
fi

printf '\nResults: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
