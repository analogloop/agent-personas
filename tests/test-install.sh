#!/bin/sh
# Offline (default) and optional live (LIVE=1) test suite for install.sh.
# Strictly POSIX sh (set -eu); runs cleanly on macOS /bin/sh and Linux dash.

set -eu

REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
INSTALLER="$REPO_ROOT/install.sh"
LIVE="${LIVE:-0}"

TMP=""
PASS=0
FAIL=0

cleanup() {
  if [ -n "$TMP" ] && [ -d "$TMP" ]; then
    rm -rf "$TMP"
  fi
}
trap cleanup EXIT INT TERM

TMP=$(mktemp -d)

ok() {
  PASS=$((PASS + 1))
  printf 'PASS  %s\n' "$1"
}

fail() {
  FAIL=$((FAIL + 1))
  printf 'FAIL  %s\n' "$1" >&2
}

assert_file() {
  if [ ! -f "$1" ]; then
    printf '  missing file: %s\n' "$1" >&2
    return 1
  fi
}

assert_no_path() {
  if [ -e "$1" ] || [ -L "$1" ]; then
    printf '  unexpected path exists: %s\n' "$1" >&2
    return 1
  fi
}

assert_symlinks_valid() {
  dir="$1"
  expected="$2"
  count=0
  for link in $(find "$dir" -type l | sort); do
    count=$((count + 1))
    if [ ! -e "$link" ]; then
      printf '  broken symlink: %s\n' "$link" >&2
      return 1
    fi
  done
  if [ "$count" -ne "$expected" ]; then
    printf '  expected %s symlinks under %s, got %s\n' "$expected" "$dir" "$count" >&2
    return 1
  fi
}

run_in_repo() {
  (cd "$REPO_ROOT" && sh "$INSTALLER" "$@")
}

# ---------------------------------------------------------------- fixtures

# Fixture A: local pack repo with 2 packs + Stage 2 reserved dirs + README noise
FIX_A="$TMP/pack repo with spaces"
mkdir -p \
  "$FIX_A/packs/software/skills/clean-code" \
  "$FIX_A/packs/software/skills/security-expert/references" \
  "$FIX_A/packs/software/personas" \
  "$FIX_A/packs/software/commands" \
  "$FIX_A/packs/ops/skills/runbook-craft" \
  "$FIX_A/skills/escaped-skill"

printf '0.1.0\n' >"$FIX_A/VERSION"
printf '# Pack README\n' >"$FIX_A/packs/software/README.md"
printf '# Reserved persona\n' >"$FIX_A/packs/software/personas/extra.md"
printf '# Reserved command\n' >"$FIX_A/packs/software/commands/extra.md"
printf '# Clean Code\n' >"$FIX_A/packs/software/skills/clean-code/SKILL.md"
printf '# Security\n' >"$FIX_A/packs/software/skills/security-expert/SKILL.md"
printf '# Canon\n' >"$FIX_A/packs/software/skills/security-expert/references/canon.md"
printf '# Runbook\n' >"$FIX_A/packs/ops/skills/runbook-craft/SKILL.md"
printf '# Escaped outside packs/\n' >"$FIX_A/skills/escaped-skill/SKILL.md"

# Fixture B: bare git repo (file:// transport) with main + v1.0 tag
FIX_B_WORK="$TMP/fix-b-work"
FIX_B_BARE="$TMP/fix-b.git"
mkdir -p \
  "$FIX_B_WORK/packs/writing/skills/writing-craft/references" \
  "$FIX_B_WORK/packs/editing/skills/copy-edit"
printf '# Writing v1\n' >"$FIX_B_WORK/packs/writing/skills/writing-craft/SKILL.md"
printf '# Modes v1\n' >"$FIX_B_WORK/packs/writing/skills/writing-craft/references/modes.md"
printf '# Copy Edit v1\n' >"$FIX_B_WORK/packs/editing/skills/copy-edit/SKILL.md"
(
  cd "$FIX_B_WORK"
  git init -q -b main
  git config user.email "test@analogloop.example"
  git config user.name "Test Runner"
  git add .
  git commit -q -m "v1.0"
  git tag v1.0
  printf '# Writing main\n' >"$FIX_B_WORK/packs/writing/skills/writing-craft/SKILL.md"
  git add .
  git commit -q -m "main update"
  git clone -q --bare "$FIX_B_WORK" "$FIX_B_BARE"
)
FIX_B_URL="file://$FIX_B_BARE"

# Fixture C: colliding pack repos (universal collision + cross-source collision)
FIX_UNIV="$TMP/fix-univ-collision"
mkdir -p "$FIX_UNIV/packs/bad/skills/ticket-writing"
printf '# Clash\n' >"$FIX_UNIV/packs/bad/skills/ticket-writing/SKILL.md"

FIX_CROSS="$TMP/fix-cross-collision"
mkdir -p "$FIX_CROSS/packs/dup/skills/clean-code"
printf '# Cross clash\n' >"$FIX_CROSS/packs/dup/skills/clean-code/SKILL.md"

FIX_EMPTY="$TMP/fix-empty-pack"
mkdir -p "$FIX_EMPTY/packs/empty/skills"

# ---------------------------------------------------------------- 1. Syntax & bashism scan

if sh -n "$INSTALLER" && sh -n "$REPO_ROOT/templates/docs-index.sh" && sh -n "$0"; then
  ok "1. POSIX syntax check (sh -n)"
else
  fail "1. POSIX syntax check (sh -n)"
fi

if awk '
  /^[[:space:]]*#/ { next }
  /<<.*EOF/ { in_hd = 1; next }
  in_hd && /^EOF$/ { in_hd = 0; next }
  in_hd { next }
  {
    line = $0
    gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
    gsub(/\047[^\047]*\047/, "\047\047", line)
    if (line ~ /(^|[[:space:];(&|])(\[\[|local[[:space:]]|source[[:space:]]|declare[[:space:]]|typeset[[:space:]]|function[[:space:]])/) {
      print FILENAME ":" NR ": " $0 > "/dev/stderr"
      bad = 1
    }
  }
  END { exit bad }
' "$INSTALLER" "$REPO_ROOT/templates/docs-index.sh"; then
  ok "2. Static POSIX bashism scan (0 hits)"
else
  fail "2. Static POSIX bashism scan"
fi

# ---------------------------------------------------------------- 3. Default install + symlinks + --check

WS1="$TMP/ws1"
mkdir -p "$WS1"
if (
  cd "$WS1"
  sh "$INSTALLER" --vendor claude --dest "$WS1/.agents" >/dev/null 2>&1 || true
) >/dev/null 2>&1; then :; fi
# Run using local checkout as source by invoking from REPO_ROOT with --dest
WS1="$TMP/ws1-real"
mkdir -p "$WS1"
if (
  cd "$REPO_ROOT"
  # Copy core files into a sub-checkout so --vendor claude writes inside WS1
  mkdir -p "$WS1/src"
  cp "$INSTALLER" "$REPO_ROOT/GUIDE.md" "$REPO_ROOT/VERSION" "$WS1/src/"
  cp -R "$REPO_ROOT/personas" "$REPO_ROOT/commands" "$REPO_ROOT/skills" "$REPO_ROOT/templates" "$WS1/src/"
  cd "$WS1/src"
  sh ./install.sh --vendor claude >/dev/null
  assert_file ".agents/personas/researcher.md"
  assert_file ".agents/commands/kevin.md"
  assert_file ".agents/profile.md"
  assert_file ".agents/templates/docs-index.sh"
  [ -x ".agents/templates/docs-index.sh" ]
  assert_no_path ".agents/.gitignore"
  assert_symlinks_valid ".claude" 11
  out=$(sh ./install.sh --vendor claude --check)
  printf '%s\n' "$out" | grep -q "in sync with"
); then
  ok "3. Default install (--vendor claude, 11 symlinks, no .agents/.gitignore, --check)"
else
  fail "3. Default install"
fi

# ---------------------------------------------------------------- 4. Local path with spaces + Stage 1 contract filtering

WS2="$TMP/ws2"
mkdir -p "$WS2"
if (
  out=$(run_in_repo --dest "$WS2/.agents" --vendor none --from "$FIX_A" --pack software 2>&1)
  printf '%s\n' "$out" | grep -q "saving machine-local path"
  assert_file "$WS2/.agents/skills/clean-code/SKILL.md"
  assert_file "$WS2/.agents/skills/security-expert/references/canon.md"
  assert_no_path "$WS2/.agents/skills/README.md"
  assert_no_path "$WS2/.agents/personas/extra.md"
  assert_no_path "$WS2/.agents/commands/extra.md"
  out=$(run_in_repo --dest "$WS2/.agents" --vendor none --check)
  printf '%s\n' "$out" | grep -q "in sync (software)"
); then
  ok "4. Local path with spaces + Stage 1 contract filtering + --check"
else
  fail "4. Local path with spaces + Stage 1 contract filtering"
fi

# ---------------------------------------------------------------- 5. --pack all expansion

WS3="$TMP/ws3"
mkdir -p "$WS3"
if (
  run_in_repo --dest "$WS3/.agents" --vendor none --from "$FIX_A" --pack all >/dev/null
  assert_file "$WS3/.agents/skills/clean-code/SKILL.md"
  assert_file "$WS3/.agents/skills/runbook-craft/SKILL.md"
); then
  ok "5. --pack all expansion across multi-pack repo"
else
  fail "5. --pack all expansion"
fi

# ---------------------------------------------------------------- 6. Git file:// transport + --pack-ref tag pinning & preservation

WS4="$TMP/ws4"
mkdir -p "$WS4"
if (
  run_in_repo --dest "$WS4/.agents" --vendor none --from "$FIX_B_URL" --pack writing --pack-ref v1.0 >/dev/null
  grep -q "# Writing v1" "$WS4/.agents/skills/writing-craft/SKILL.md"
  grep -q "$FIX_B_URL|v1.0|writing" "$WS4/.agents/.personas-sources"
  # Re-run without --pack-ref: must preserve pinned v1.0
  run_in_repo --dest "$WS4/.agents" --vendor none --from "$FIX_B_URL" --pack writing,editing >/dev/null
  grep -q "$FIX_B_URL|v1.0|writing editing" "$WS4/.agents/.personas-sources"
  grep -q "# Writing v1" "$WS4/.agents/skills/writing-craft/SKILL.md"
  assert_file "$WS4/.agents/skills/copy-edit/SKILL.md"
  # Explicit --pack-ref main updates ref (use --force to overwrite changed upstream file)
  run_in_repo --dest "$WS4/.agents" --vendor none --from "$FIX_B_URL" --pack writing --pack-ref main --force >/dev/null
  grep -qF "$FIX_B_URL|main|writing" "$WS4/.agents/.personas-sources"
  grep -q "# Writing main" "$WS4/.agents/skills/writing-craft/SKILL.md"
); then
  ok "6. Git file:// clone + --pack-ref tag pinning, preservation, and update"
else
  fail "6. Git file:// clone + --pack-ref"
fi

# ---------------------------------------------------------------- 7. Multi-source merge + filtered --pack none

WS5="$TMP/ws5"
mkdir -p "$WS5"
if (
  run_in_repo --dest "$WS5/.agents" --vendor none --from "$FIX_A" --pack software >/dev/null
  run_in_repo --dest "$WS5/.agents" --vendor none --from "$FIX_B_URL" --pack writing >/dev/null
  [ "$(wc -l <"$WS5/.agents/.personas-sources" | tr -d ' ')" -eq 2 ]
  out=$(run_in_repo --dest "$WS5/.agents" --vendor none --check)
  printf '%s\n' "$out" | grep -q "in sync with"
  # Unregister FIX_B_URL: warns only on writing-craft, not active clean-code
  out=$(run_in_repo --dest "$WS5/.agents" --vendor none --from "$FIX_B_URL" --pack none 2>&1)
  printf '%s\n' "$out" | grep -q "writing-craft"
  if printf '%s\n' "$out" | grep -q "clean-code"; then
    exit 1
  fi
  assert_file "$WS5/.agents/skills/writing-craft/SKILL.md"
  [ "$(wc -l <"$WS5/.agents/.personas-sources" | tr -d ' ')" -eq 1 ]
); then
  ok "7. Multi-source merge + bare --check + filtered --pack none"
else
  fail "7. Multi-source merge + --pack none"
fi

# ---------------------------------------------------------------- 8. Local-edit preservation vs --force + --check drift

WS6="$TMP/ws6"
mkdir -p "$WS6"
if (
  run_in_repo --dest "$WS6/.agents" --vendor none --from "$FIX_A" --pack software >/dev/null
  printf '# Local edit\n' >>"$WS6/.agents/skills/clean-code/SKILL.md"
  out=$(run_in_repo --dest "$WS6/.agents" --vendor none --check)
  printf '%s\n' "$out" | grep -q "differs"
  run_in_repo --dest "$WS6/.agents" --vendor none >/dev/null
  grep -q "# Local edit" "$WS6/.agents/skills/clean-code/SKILL.md"
  run_in_repo --dest "$WS6/.agents" --vendor none --force >/dev/null
  if grep -q "# Local edit" "$WS6/.agents/skills/clean-code/SKILL.md"; then
    exit 1
  fi
); then
  ok "8. Local-edit preservation vs --force + --check drift"
else
  fail "8. Local-edit preservation vs --force"
fi

# ---------------------------------------------------------------- 9. Unreachable source fails --check non-zero

WS7="$TMP/ws7"
FIX_GONE="$TMP/fix-gone"
mkdir -p "$WS7" "$FIX_GONE/packs/temp/skills/temp-skill"
printf '# Temp\n' >"$FIX_GONE/packs/temp/skills/temp-skill/SKILL.md"
if (
  run_in_repo --dest "$WS7/.agents" --vendor none --from "$FIX_GONE" --pack temp >/dev/null
  rm -rf "$FIX_GONE"
  if out=$(run_in_repo --dest "$WS7/.agents" --vendor none --check 2>&1); then
    exit 1
  fi
  if printf '%s\n' "$out" | grep -q "in sync with"; then
    exit 1
  fi
); then
  ok "9. Unreachable source exits non-zero on --check (never claims in sync)"
else
  fail "9. Unreachable source --check"
fi

# ---------------------------------------------------------------- 10. Fail-closed collisions (universal & cross-source)

WS8="$TMP/ws8"
mkdir -p "$WS8"
if (
  if run_in_repo --dest "$WS8/.agents" --vendor none --from "$FIX_UNIV" --pack bad >/dev/null 2>&1; then
    exit 1
  fi
  assert_no_path "$WS8/.agents/skills/ticket-writing/SKILL.md"
  run_in_repo --dest "$WS8/.agents" --vendor none --from "$FIX_A" --pack software >/dev/null
  if run_in_repo --dest "$WS8/.agents" --vendor none --from "$FIX_CROSS" --pack dup >/dev/null 2>&1; then
    exit 1
  fi
  grep -q "# Clean Code" "$WS8/.agents/skills/clean-code/SKILL.md"
); then
  ok "10. Fail-closed collisions (universal skill and cross-source)"
else
  fail "10. Fail-closed collisions"
fi

# ---------------------------------------------------------------- 11. Legacy .personas-packs read-only --check & cleanup

WS9="$TMP/ws9"
mkdir -p "$WS9/.agents"
printf '0.1.0\n' >"$WS9/.agents/.personas-version"
printf 'software\n' >"$WS9/.agents/.personas-packs"
if (
  out=$(run_in_repo --dest "$WS9/.agents" --vendor none --check 2>&1 || true)
  printf '%s\n' "$out" | grep -q "analogloop/agent-skill-packs"
  assert_file "$WS9/.agents/.personas-packs"
  assert_no_path "$WS9/.agents/.personas-sources"
  # Empty legacy file cleans up cleanly on normal install
  printf '\n' >"$WS9/.agents/.personas-packs"
  run_in_repo --dest "$WS9/.agents" --vendor none >/dev/null
  assert_no_path "$WS9/.agents/.personas-packs"
); then
  ok "11. Legacy .personas-packs read-only --check and migration cleanup"
else
  fail "11. Legacy .personas-packs handling"
fi

# ---------------------------------------------------------------- 12. Security regressions (option injection & path traversal)

WS10="$TMP/ws10"
mkdir -p "$WS10"
if (
  # CLI option injection on --from
  if run_in_repo --dest "$WS10/.agents" --vendor none --from "--upload-pack=echo_INJECTED.git" --pack software >/dev/null 2>&1; then
    exit 1
  fi
  # CLI option injection on --pack-ref and --ref
  if run_in_repo --dest "$WS10/.agents" --vendor none --from "$FIX_B_URL" --pack writing --pack-ref "--upload-pack=evil" >/dev/null 2>&1; then
    exit 1
  fi
  if run_in_repo --dest "$WS10/.agents" --vendor none --ref "-badref" >/dev/null 2>&1; then
    exit 1
  fi
  # CLI path traversal on --pack
  for bad_pack in ".." "../foo" "a/b" "-evil" ".hidden"; do
    if run_in_repo --dest "$WS10/.agents" --vendor none --from "$FIX_A" --pack "$bad_pack" >/dev/null 2>&1; then
      exit 1
    fi
  done
  assert_no_path "$WS10/.agents/skills/escaped-skill/SKILL.md"
  # Committed .personas-sources poisoning (option injection + path traversal)
  mkdir -p "$WS10/.agents"
  printf '0.1.0\n' >"$WS10/.agents/.personas-version"
  printf '%s|main|..\n' "$FIX_A" >"$WS10/.agents/.personas-sources"
  if run_in_repo --dest "$WS10/.agents" --vendor none --check >/dev/null 2>&1; then
    exit 1
  fi
  if run_in_repo --dest "$WS10/.agents" --vendor none >/dev/null 2>&1; then
    exit 1
  fi
  assert_no_path "$WS10/.agents/skills/escaped-skill/SKILL.md"
  printf '%s\n' "--upload-pack=evil.git|main|software" >"$WS10/.agents/.personas-sources"
  if run_in_repo --dest "$WS10/.agents" --vendor none --check >/dev/null 2>&1; then
    exit 1
  fi
  printf '%s|--upload-pack=evil|writing\n' "$FIX_B_URL" >"$WS10/.agents/.personas-sources"
  if run_in_repo --dest "$WS10/.agents" --vendor none --check >/dev/null 2>&1; then
    exit 1
  fi
); then
  ok "12. Security regressions (Git option injection and pack-name path traversal)"
else
  fail "12. Security regressions"
fi

# ---------------------------------------------------------------- 13. CLI error validation & removed --local

WS11="$TMP/ws11"
mkdir -p "$WS11"
if (
  if run_in_repo --dest "$WS11/.agents" --vendor none --local /tmp/foo >/dev/null 2>&1; then exit 1; fi
  if run_in_repo --dest "$WS11/.agents" --vendor none --from "$FIX_A" >/dev/null 2>&1; then exit 1; fi
  if run_in_repo --dest "$WS11/.agents" --vendor none --pack-ref v1.0 >/dev/null 2>&1; then exit 1; fi
  if run_in_repo --dest "$WS11/.agents" --vendor none --from "$FIX_A" --pack nonexistent >/dev/null 2>&1; then exit 1; fi
  if run_in_repo --dest "$WS11/.agents" --vendor none --from "$FIX_EMPTY" --pack empty >/dev/null 2>&1; then exit 1; fi
  if run_in_repo --dest "$WS11/.agents" --vendor none --from "not-a-valid-source" --pack software >/dev/null 2>&1; then exit 1; fi
  if run_in_repo --dest "$WS11/.agents" --vendor none --from "$FIX_A" --pack none,software >/dev/null 2>&1; then exit 1; fi
); then
  ok "13. CLI error handling (including removed --local flag)"
else
  fail "13. CLI error handling"
fi

# ---------------------------------------------------------------- 14. Subset --personas (character & role names)

WS12="$TMP/ws12"
mkdir -p "$WS12"
if (
  run_in_repo --dest "$WS12/.agents" --vendor none --personas kevin,reviewer >/dev/null
  assert_file "$WS12/.agents/personas/researcher.md"
  assert_file "$WS12/.agents/commands/kevin.md"
  assert_file "$WS12/.agents/personas/reviewer.md"
  assert_file "$WS12/.agents/commands/holt.md"
  assert_no_path "$WS12/.agents/personas/planner.md"
  assert_no_path "$WS12/.agents/personas/implementer.md"
); then
  ok "14. Subset --personas install (character and role aliases)"
else
  fail "14. Subset --personas install"
fi

# ---------------------------------------------------------------- 15. Out-of-box docs-index.sh generator & --check

WS13="$TMP/ws13"
mkdir -p "$WS13"
if (
  run_in_repo --dest "$WS13/.agents" --vendor none >/dev/null
  IDX_SCRIPT="$WS13/.agents/templates/docs-index.sh"
  [ -x "$IDX_SCRIPT" ]
  # Empty docs dir passes --check cleanly
  sh "$IDX_SCRIPT" --docs-dir "$WS13/docs" --check >/dev/null
  # Populate research, spec, and multi-round reviews (including round 10 > round 2)
  mkdir -p "$WS13/docs/research" "$WS13/docs/specs" "$WS13/docs/reviews"
  printf '# Research\n' >"$WS13/docs/research/2026-08-08-q3-kit.md"
  printf '# Q3 Kit\n\n**Date**: 2026-08-08\n**Status**: In progress\n' >"$WS13/docs/specs/q3-kit.md"
  printf "# Review 1\n\n**Verdict**: \`needs-work\` (2 blockers)\n" >"$WS13/docs/reviews/2026-08-09-q3-kit.md"
  printf "# Review 2\n\n**Verdict**: \`needs-work\`\n" >"$WS13/docs/reviews/2026-08-09-q3-kit-2.md"
  printf "# Review 10\n\n**Verdict**: \`ship\`\n" >"$WS13/docs/reviews/2026-08-09-q3-kit-10.md"
  # Missing INDEX.md fails --check once artifacts exist
  if sh "$IDX_SCRIPT" --docs-dir "$WS13/docs" --check >/dev/null 2>&1; then
    exit 1
  fi
  # Generate and verify content + --check pass
  sh "$IDX_SCRIPT" --docs-dir "$WS13/docs" >/dev/null
  assert_file "$WS13/docs/INDEX.md"
  grep -qF "| \`q3-kit\` | In progress | [brief](research/2026-08-08-q3-kit.md) | [spec](specs/q3-kit.md) | [review](reviews/2026-08-09-q3-kit-10.md) | \`ship\` |" "$WS13/docs/INDEX.md"
  sh "$IDX_SCRIPT" --docs-dir "$WS13/docs" --check >/dev/null
  # Stale INDEX.md fails --check
  printf 'stale\n' >>"$WS13/docs/INDEX.md"
  if sh "$IDX_SCRIPT" --docs-dir "$WS13/docs" --check >/dev/null 2>&1; then
    exit 1
  fi
); then
  ok "15. Out-of-box docs-index.sh generation, round ordering, and --check"
else
  fail "15. Out-of-box docs-index.sh"
fi

# ---------------------------------------------------------------- 16. Optional live smoke test (LIVE=1)

if [ "$LIVE" = "1" ]; then
  WS_LIVE="$TMP/ws-live"
  mkdir -p "$WS_LIVE"
  if (
    run_in_repo --dest "$WS_LIVE/.agents" --vendor none --pack software >/dev/null
    assert_file "$WS_LIVE/.agents/skills/clean-code/SKILL.md"
    assert_file "$WS_LIVE/.agents/skills/security-expert/SKILL.md"
    assert_file "$WS_LIVE/.agents/skills/commit-conventions/SKILL.md"
    out=$(run_in_repo --dest "$WS_LIVE/.agents" --vendor none --check)
    printf '%s\n' "$out" | grep -q "in sync with"
  ); then
    ok "16. Live fetch from analogloop/agent-skill-packs (--pack software + --check)"
  else
    fail "16. Live fetch from analogloop/agent-skill-packs"
  fi
else
  printf 'SKIP  16. Live fetch (set LIVE=1 to test live analogloop/agent-skill-packs)\n'
fi

printf '\nResults: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
