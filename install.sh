#!/bin/sh
# Install agent-personas into the repo you are standing in.
#
#   curl -fsSL https://raw.githubusercontent.com/analogloop/agent-personas/main/install.sh | sh
#
# Canonical content goes to .agents/. Vendor directories get relative symlinks back to it, so
# every artifact has exactly one source of truth. Run again to upgrade.

set -eu

REPO="analogloop/agent-personas"
DEFAULT_PACK_SOURCE="analogloop/agent-skill-packs"
REF="main"
VENDOR="claude"
ROLES="researcher reviewer planner implementer"
PACKS=""
PACKS_SET=0
FROM=""
FROM_SET=0
PACK_REF="main"
PACK_REF_SET=0
FORCE=0
CHECK=0
SRC=""
DEST=".agents"
TMP=""

RED=''
GREEN=''
YELLOW=''
DIM=''
OFF=''
if [ -t 1 ]; then
  RED=$(printf '\033[31m')
  GREEN=$(printf '\033[32m')
  YELLOW=$(printf '\033[33m')
  DIM=$(printf '\033[2m')
  OFF=$(printf '\033[0m')
fi

say() { printf '%s\n' "$*"; }
ok() { printf '%s✓%s %s\n' "$GREEN" "$OFF" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$OFF" "$*"; }
die() {
  printf '%s✗%s %s\n' "$RED" "$OFF" "$*" >&2
  exit 1
}

cleanup() {
  if [ -n "$TMP" ] && [ -d "$TMP" ]; then
    rm -rf "$TMP"
  fi
}
trap cleanup EXIT INT TERM

usage() {
  cat <<'EOF'
Usage: install.sh [options]

  --vendor <name>      claude | cursor | none          (default: claude)
  --personas <list>    comma-separated subset of researcher,reviewer,planner,implementer
                       character names also work: kevin,holt,santiago,jake
  --pack <list>        comma-separated domain skill packs (e.g. software, all, none)
  --from <source>      pack repo source: owner/repo, git URL, or local directory path
                       (requires --pack; default: analogloop/agent-skill-packs)
  --pack-ref <ref>     branch or tag for --from        (default: main)
  --ref <git-ref>      branch or tag for agent-personas (default: main)
  --dest <dir>         canonical install directory     (default: .agents)
  --check              report drift against upstream and exit, changing nothing
  --force              overwrite local edits to installed files
  -h, --help           show this help

Examples:
  install.sh
  install.sh --pack software
  install.sh --from git@github.com:analogloop/agent-skill-packs-private.git --pack writing
  install.sh --from ../my-skill-packs --pack hardware
  install.sh --from git@github.com:analogloop/agent-skill-packs-private.git --pack none
  install.sh --personas reviewer,planner --vendor none
  install.sh --check
EOF
}

# ---------------------------------------------------------------- helpers

strip_trailing_slash() {
  sts_val="$1"
  while [ "$sts_val" != "/" ]; do
    case "$sts_val" in
    */) sts_val="${sts_val%/}" ;;
    *) break ;;
    esac
  done
  printf '%s' "$sts_val"
}

is_github_shorthand() {
  case "$1" in
  "" | /* | */ | */*/* | .* | */.* | *[!A-Za-z0-9._/-]*) return 1 ;;
  */*) return 0 ;;
  *) return 1 ;;
  esac
}

is_valid_ref() {
  case "$1" in
  "" | -* | .* | /* | */ | *//* | *..* | *\|* | *[!A-Za-z0-9._/@+-]*) return 1 ;;
  *) return 0 ;;
  esac
}

is_valid_pack_name() {
  case "$1" in
  "" | . | .. | .* | -* | */* | *[!A-Za-z0-9._-]*) return 1 ;;
  *) return 0 ;;
  esac
}

# Outputs: local | git | github | invalid
classify_source() {
  cs_src="$1"
  case "$cs_src" in
  "" | -*)
    printf 'invalid'
    return 0
    ;;
  git@* | ssh://* | https://* | http://* | file://* | *.git)
    printf 'git'
    return 0
    ;;
  /* | ./* | ../* | . | ..)
    printf 'local'
    return 0
    ;;
  esac
  if [ -d "$cs_src" ]; then
    printf 'local'
    return 0
  fi
  if is_github_shorthand "$cs_src"; then
    printf 'github'
    return 0
  fi
  printf 'invalid'
}

# Populates FETCH_DIR on success (returns 0), or FETCH_ERR on failure (returns 1).
FETCH_DIR=""
FETCH_ERR=""
PACK_FETCH_SEQ=0

fetch_pack_source() {
  fp_src="$1"
  fp_ref="$2"
  FETCH_DIR=""
  FETCH_ERR=""
  if ! is_valid_ref "$fp_ref"; then
    FETCH_ERR="invalid pack ref '$fp_ref' for source '$fp_src'"
    return 1
  fi
  fp_kind=$(classify_source "$fp_src")

  case "$fp_kind" in
  local)
    if [ ! -d "$fp_src" ]; then
      FETCH_ERR="local pack directory not found: $fp_src (use --from <git-url> for shared repos or --pack none --from \"$fp_src\" to unregister)"
      return 1
    fi
    if [ ! -d "$fp_src/packs" ]; then
      FETCH_ERR="local pack source '$fp_src' is missing a packs/ directory (expected packs/<name>/skills/)"
      return 1
    fi
    FETCH_DIR="$fp_src"
    return 0
    ;;
  git)
    if ! command -v git >/dev/null 2>&1; then
      FETCH_ERR="git is required to fetch $fp_src"
      return 1
    fi
    PACK_FETCH_SEQ=$((PACK_FETCH_SEQ + 1))
    fp_clone="$TMP/pack-git-$PACK_FETCH_SEQ"
    fp_errfile="$TMP/pack-git-$PACK_FETCH_SEQ.err"
    say "${DIM}cloning $fp_src ($fp_ref)${OFF}"
    if ! GIT_TERMINAL_PROMPT=0 git clone --depth 1 --branch "$fp_ref" -- "$fp_src" "$fp_clone" >/dev/null 2>"$fp_errfile"; then
      fp_detail=$(head -n 3 "$fp_errfile" | tr '\n' ' ')
      FETCH_ERR="could not clone $fp_src@$fp_ref (${fp_detail% }). Confirm SSH access (ssh -T git@github.com) or Git credentials and verify the ref exists."
      return 1
    fi
    if [ ! -d "$fp_clone/packs" ]; then
      FETCH_ERR="pack repo '$fp_src@$fp_ref' is missing a packs/ directory (expected packs/<name>/skills/)"
      return 1
    fi
    FETCH_DIR="$fp_clone"
    return 0
    ;;
  github)
    if ! command -v curl >/dev/null 2>&1; then
      FETCH_ERR="curl is required to fetch $fp_src"
      return 1
    fi
    if ! command -v tar >/dev/null 2>&1; then
      FETCH_ERR="tar is required to fetch $fp_src"
      return 1
    fi
    PACK_FETCH_SEQ=$((PACK_FETCH_SEQ + 1))
    fp_tar="$TMP/pack-gh-$PACK_FETCH_SEQ.tar.gz"
    fp_extract="$TMP/pack-gh-$PACK_FETCH_SEQ"
    mkdir -p "$fp_extract"
    say "${DIM}fetching $fp_src@$fp_ref${OFF}"
    if ! curl -fsSL "https://codeload.github.com/$fp_src/tar.gz/$fp_ref" -o "$fp_tar" 2>/dev/null; then
      FETCH_ERR="could not download $fp_src@$fp_ref. Verify the repo and ref exist; for private repos, use a Git SSH URL: --from git@github.com:$fp_src.git"
      return 1
    fi
    if ! tar -xzf "$fp_tar" -C "$fp_extract" 2>/dev/null; then
      FETCH_ERR="could not extract archive for $fp_src@$fp_ref"
      return 1
    fi
    fp_root=""
    for fp_d in "$fp_extract"/*/; do
      if [ -d "$fp_d" ]; then
        fp_root="${fp_d%/}"
        break
      fi
    done
    if [ -z "$fp_root" ] || [ ! -d "$fp_root/packs" ]; then
      FETCH_ERR="pack repo '$fp_src@$fp_ref' is missing a packs/ directory (expected packs/<name>/skills/)"
      return 1
    fi
    FETCH_DIR="$fp_root"
    return 0
    ;;
  *)
    FETCH_ERR="unrecognized --from source: $fp_src (use owner/repo, a git URL, or a local directory path)"
    return 1
    ;;
  esac
}

list_available_packs() {
  lap_dir="$1/packs"
  lap_out=""
  for lap_d in "$lap_dir"/*; do
    [ -d "$lap_d" ] || continue
    lap_name=$(basename "$lap_d")
    if [ -n "$lap_out" ]; then
      lap_out="$lap_out, $lap_name"
    else
      lap_out="$lap_name"
    fi
  done
  if [ -n "$lap_out" ]; then
    printf '%s' "$lap_out"
  else
    printf '(none)'
  fi
}

# Resolves pack list for a fetched source directory into RESOLVED_PACK_LIST (space-separated, deduped)
# and appends manifest entries to $4. Sets PACK_ERR and returns 1 on validation failure.
RESOLVED_PACK_LIST=""
PACK_ERR=""

collect_pack_entries() {
  cp_src="$1"
  cp_root="$2"
  cp_raw_packs="$3"
  cp_manifest="$4"
  RESOLVED_PACK_LIST=""
  PACK_ERR=""
  cp_expanded=""

  for cp_p in $cp_raw_packs; do
    case "$cp_p" in
    "") continue ;;
    none) continue ;;
    all)
      cp_found_any=0
      for cp_d in "$cp_root/packs"/*; do
        [ -d "$cp_d" ] || continue
        cp_name=$(basename "$cp_d")
        is_valid_pack_name "$cp_name" || continue
        cp_found_any=1
        cp_expanded="${cp_expanded}${cp_expanded:+ }${cp_name}"
      done
      if [ "$cp_found_any" -eq 0 ]; then
        PACK_ERR="no packs found under '$cp_src/packs/'"
        return 1
      fi
      ;;
    *)
      if ! is_valid_pack_name "$cp_p"; then
        PACK_ERR="invalid pack name '$cp_p' in '$cp_src' (must be a single slug without slashes or leading '.'/'-')"
        return 1
      fi
      if [ ! -d "$cp_root/packs/$cp_p" ]; then
        cp_avail=$(list_available_packs "$cp_root")
        PACK_ERR="unknown pack '$cp_p' in '$cp_src' (available: $cp_avail)"
        return 1
      fi
      cp_expanded="${cp_expanded}${cp_expanded:+ }${cp_p}"
      ;;
    esac
  done

  if [ -z "$cp_expanded" ]; then
    PACK_ERR="no packs selected for '$cp_src'"
    return 1
  fi

  RESOLVED_PACK_LIST=$(printf '%s\n' "$cp_expanded" | tr ' ' '\n' | awk 'NF && !seen[$0]++' | tr '\n' ' ')
  RESOLVED_PACK_LIST="${RESOLVED_PACK_LIST% }"

  for cp_p in $RESOLVED_PACK_LIST; do
    cp_skills_dir="$cp_root/packs/$cp_p/skills"
    if [ ! -d "$cp_skills_dir" ]; then
      PACK_ERR="pack '$cp_p' in '$cp_src' is missing a skills/ directory (expected packs/$cp_p/skills/<skill>/SKILL.md)"
      return 1
    fi

    cp_has_skill=0
    for cp_sk in "$cp_skills_dir"/*; do
      [ -d "$cp_sk" ] || continue
      [ -f "$cp_sk/SKILL.md" ] || continue
      cp_has_skill=1
      cp_origin="$cp_src:$cp_p"
      cp_files="$TMP/pack-skill-files"
      find "$cp_sk" -type f -name '*.md' | sort >"$cp_files"
      while IFS= read -r cp_f; do
        [ -n "$cp_f" ] || continue
        cp_rel="${cp_f#"$cp_skills_dir/"}"
        printf '%s|%s|%s\n' "$cp_f" "skills/$cp_rel" "$cp_origin" >>"$cp_manifest"
      done <"$cp_files"
    done

    if [ "$cp_has_skill" -eq 0 ]; then
      PACK_ERR="pack '$cp_p' in '$cp_src' contains no valid skill directory with SKILL.md under packs/$cp_p/skills/"
      return 1
    fi
  done

  return 0
}

# ---------------------------------------------------------------- arguments

while [ $# -gt 0 ]; do
  case "$1" in
  --vendor)
    VENDOR="${2:?--vendor needs a value}"
    shift 2
    ;;
  --personas)
    ROLES_RAW="${2:?--personas needs a value}"
    shift 2
    ROLES=$(printf '%s' "$ROLES_RAW" | tr ',' ' ')
    ;;
  --pack)
    PACKS_RAW="${2:?--pack needs a value}"
    shift 2
    PACKS=$(printf '%s' "$PACKS_RAW" | tr ',' ' ')
    PACKS_SET=1
    ;;
  --from)
    FROM="${2:?--from needs a value}"
    FROM_SET=1
    shift 2
    ;;
  --pack-ref)
    PACK_REF="${2:?--pack-ref needs a value}"
    PACK_REF_SET=1
    shift 2
    ;;
  --ref)
    REF="${2:?--ref needs a value}"
    shift 2
    ;;
  --dest)
    DEST="${2:?--dest needs a value}"
    shift 2
    ;;
  --check)
    CHECK=1
    shift
    ;;
  --force)
    FORCE=1
    shift
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  *) die "unknown option: $1  (try --help)" ;;
  esac
done

case "$VENDOR" in
claude | cursor | none) ;;
*) die "unknown vendor: $VENDOR  (claude, cursor, or none)" ;;
esac

if [ "$FROM_SET" -eq 1 ] && [ "$PACKS_SET" -eq 0 ]; then
  die "--from requires --pack <list>"
fi

if [ "$PACK_REF_SET" -eq 1 ] && [ "$PACKS_SET" -eq 0 ]; then
  die "--pack-ref requires --pack <list>"
fi

if [ "$PACKS_SET" -eq 1 ] && [ "$FROM_SET" -eq 0 ]; then
  FROM="$DEFAULT_PACK_SOURCE"
fi

case "$DEST" in
*\|*) die "--dest must not contain '|'" ;;
esac
case "$FROM" in
*\|*) die "--from must not contain '|'" ;;
esac
is_valid_ref "$REF" || die "invalid --ref: $REF"
is_valid_ref "$PACK_REF" || die "invalid --pack-ref: $PACK_REF"

REMOVE_SOURCE=0
if [ "$PACKS_SET" -eq 1 ]; then
  FROM=$(strip_trailing_slash "$FROM")

  HAS_NONE=0
  HAS_OTHER=0
  for p in $PACKS; do
    case "$p" in
    "") ;;
    none) HAS_NONE=1 ;;
    all) HAS_OTHER=1 ;;
    *)
      is_valid_pack_name "$p" || die "invalid pack name '$p' (must be a single slug without slashes or leading '.'/'-')"
      HAS_OTHER=1
      ;;
    esac
  done

  if [ "$HAS_NONE" -eq 1 ] && [ "$HAS_OTHER" -eq 1 ]; then
    die "--pack none cannot be combined with other packs"
  fi
  if [ "$HAS_NONE" -eq 0 ] && [ "$HAS_OTHER" -eq 0 ]; then
    die "--pack needs at least one pack name (or 'all' / 'none')"
  fi
  if [ "$HAS_NONE" -eq 1 ]; then
    REMOVE_SOURCE=1
  else
    FROM_KIND=$(classify_source "$FROM")
    if [ "$FROM_KIND" = "invalid" ]; then
      die "unrecognized --from source: $FROM (use owner/repo, a git URL, or a local directory path)"
    fi
    if [ "$FROM_KIND" = "local" ]; then
      case "$FROM" in
      /* | ./* | ../* | . | ..) ;;
      *) FROM="./$FROM" ;;
      esac
    fi
  fi
fi

# role name -> persona file, command file
resolve_role() {
  case "$1" in
  researcher | kevin) echo "researcher kevin" ;;
  reviewer | holt) echo "reviewer holt" ;;
  planner | santiago) echo "planner santiago" ;;
  implementer | jake) echo "implementer jake" ;;
  *) die "unknown persona: $1  (researcher, reviewer, planner, implementer)" ;;
  esac
}

for r in $ROLES; do resolve_role "$r" >/dev/null; done

TMP=$(mktemp -d)

# ---------------------------------------------------------------- locate target

if [ ! -d .git ] && ! git rev-parse --git-dir >/dev/null 2>&1; then
  warn "not inside a git repository; installing into $(pwd) anyway"
fi

# ---------------------------------------------------------------- obtain base source

if [ -f "personas/reviewer.md" ] && [ -f "GUIDE.md" ]; then
  SRC="."
  say "${DIM}using the local checkout as the source${OFF}"
else
  command -v curl >/dev/null 2>&1 || die "curl is required"
  command -v tar >/dev/null 2>&1 || die "tar is required"
  say "${DIM}fetching $REPO@$REF${OFF}"
  # download first, then extract: piping curl into tar hides curl's exit status
  curl -fsSL "https://codeload.github.com/$REPO/tar.gz/$REF" -o "$TMP/src.tar.gz" ||
    die "could not download $REPO@$REF. Does that ref exist and is the repo pushed?"
  mkdir -p "$TMP/base"
  tar -xzf "$TMP/src.tar.gz" -C "$TMP/base" || die "could not extract the archive"
  for d in "$TMP/base"/agent-personas-*/; do
    if [ -d "$d" ]; then
      SRC="${d%/}"
      break
    fi
  done
  [ -n "$SRC" ] || die "unexpected archive layout"
fi

VERSION="0.0.0"
[ -f "$SRC/VERSION" ] && VERSION=$(cat "$SRC/VERSION")

# ---------------------------------------------------------------- load & merge pack sources

SOURCES_FILE="$DEST/.personas-sources"
LEGACY_PACKS_FILE="$DEST/.personas-packs"
SOURCES_IN="$TMP/sources.in"
SOURCES_PLANNED="$TMP/sources.planned"
SOURCES_RESOLVED="$TMP/sources.resolved"
: >"$SOURCES_IN"
: >"$SOURCES_PLANNED"
: >"$SOURCES_RESOLVED"

MIGRATED_LEGACY=0
if [ -f "$SOURCES_FILE" ]; then
  awk 'NF { print }' "$SOURCES_FILE" >"$SOURCES_IN"
elif [ -f "$LEGACY_PACKS_FILE" ]; then
  MIGRATED_LEGACY=1
  legacy_packs=$(tr '\n' ' ' <"$LEGACY_PACKS_FILE" | awk '{$1=$1; print}')
  if [ -n "$legacy_packs" ]; then
    printf '%s|%s|%s\n' "$DEFAULT_PACK_SOURCE" "main" "$legacy_packs" >"$SOURCES_IN"
  fi
fi

REMOVED_FOUND=0
if [ "$PACKS_SET" -eq 0 ]; then
  cp "$SOURCES_IN" "$SOURCES_PLANNED"
else
  FOUND_IN_EXISTING=0
  while IFS='|' read -r s_src s_ref s_packs; do
    [ -n "$s_src" ] || continue
    s_src_norm=$(strip_trailing_slash "$s_src")
    if [ "$s_src_norm" = "$FROM" ]; then
      FOUND_IN_EXISTING=1
      if [ "$REMOVE_SOURCE" -eq 1 ]; then
        REMOVED_FOUND=1
        continue
      fi
      merge_ref="$PACK_REF"
      if [ "$PACK_REF_SET" -eq 0 ] && [ -n "$s_ref" ]; then
        merge_ref="$s_ref"
      fi
      printf '%s|%s|%s\n' "$FROM" "$merge_ref" "$PACKS" >>"$SOURCES_PLANNED"
    else
      printf '%s|%s|%s\n' "$s_src_norm" "$s_ref" "$s_packs" >>"$SOURCES_PLANNED"
    fi
  done <"$SOURCES_IN"

  if [ "$FOUND_IN_EXISTING" -eq 0 ] && [ "$REMOVE_SOURCE" -eq 0 ]; then
    printf '%s|%s|%s\n' "$FROM" "$PACK_REF" "$PACKS" >>"$SOURCES_PLANNED"
  fi
fi

# ---------------------------------------------------------------- build base manifest

MANIFEST="$TMP/manifest"
: >"$MANIFEST"

for r in $ROLES; do
  role_pair=$(resolve_role "$r")
  role_file=${role_pair%% *}
  role_cmd=${role_pair#* }
  {
    printf '%s|%s|%s\n' "$SRC/personas/$role_file.md" "personas/$role_file.md" "agent-personas"
    printf '%s|%s|%s\n' "$SRC/commands/$role_cmd.md" "commands/$role_cmd.md" "agent-personas"
  } >>"$MANIFEST"
done

BASE_SKILL_FILES="$TMP/base-skill-files"
find "$SRC/skills" -type f -name '*.md' | sort >"$BASE_SKILL_FILES"
while IFS= read -r f; do
  [ -n "$f" ] || continue
  rel="${f#"$SRC/"}"
  printf '%s|%s|%s\n' "$f" "$rel" "agent-personas" >>"$MANIFEST"
done <"$BASE_SKILL_FILES"

{
  printf '%s|%s|%s\n' "$SRC/templates/profile.md" "templates/profile.md" "agent-personas"
  printf '%s|%s|%s\n' "$SRC/templates/docs-index.sh" "templates/docs-index.sh" "agent-personas"
  printf '%s|%s|%s\n' "$SRC/templates/skill/SKILL.md" "templates/skill/SKILL.md" "agent-personas"
  printf '%s|%s|%s\n' "$SRC/templates/skill/references/canon.md" "templates/skill/references/canon.md" "agent-personas"
} >>"$MANIFEST"

# Helper: check fail-closed skill collisions across entire manifest
check_collisions() {
  cc_manifest="$1"
  cc_hit=$(awk -F'|' '
    {
      n = split($2, parts, "/")
      if (n >= 3 && parts[1] == "skills") {
        skill = parts[2]
        origin = $3
        if (skill in owner && owner[skill] != origin) {
          printf "%s|%s|%s\n", skill, owner[skill], origin
          exit 0
        }
        owner[skill] = origin
      }
    }
  ' "$cc_manifest")
  if [ -n "$cc_hit" ]; then
    cc_skill=${cc_hit%%|*}
    cc_rest=${cc_hit#*|}
    cc_o1=${cc_rest%%|*}
    cc_o2=${cc_rest#*|}
    die "skill name collision for '$cc_skill': provided by both '$cc_o1' and '$cc_o2'"
  fi
}

# ---------------------------------------------------------------- check mode

if [ "$CHECK" -eq 1 ]; then
  [ -d "$DEST" ] || die "no $DEST/ here; nothing to check"
  installed="unknown"
  [ -f "$DEST/.personas-version" ] && installed=$(cat "$DEST/.personas-version")
  say "installed: $installed    upstream: $VERSION"
  if [ "$MIGRATED_LEGACY" -eq 1 ]; then
    say "${DIM}(reading legacy $LEGACY_PACKS_FILE; re-run without --check to migrate to $SOURCES_FILE)${OFF}"
  fi
  say ""

  total_drift=0
  total_missing=0
  unreachable=0

  # Base framework check
  base_drift=0
  base_missing=0
  while IFS='|' read -r m_src m_dest _; do
    [ -n "$m_src" ] || continue
    if [ ! -f "$DEST/$m_dest" ]; then
      printf '  %smissing%s  %s\n' "$YELLOW" "$OFF" "$m_dest"
      base_missing=$((base_missing + 1))
    elif ! cmp -s "$m_src" "$DEST/$m_dest"; then
      printf '  %sdiffers%s  %s\n' "$YELLOW" "$OFF" "$m_dest"
      base_drift=$((base_drift + 1))
    fi
  done <"$MANIFEST"
  total_drift=$((total_drift + base_drift))
  total_missing=$((total_missing + base_missing))

  # Per-source external pack checks
  while IFS='|' read -r s_src s_ref s_packs; do
    [ -n "$s_src" ] || continue
    say ""
    say "source: $s_src ($s_ref)  packs: $s_packs"
    if ! fetch_pack_source "$s_src" "$s_ref"; then
      warn "unreachable: $FETCH_ERR"
      unreachable=$((unreachable + 1))
      continue
    fi
    src_manifest="$TMP/src-check-manifest"
    : >"$src_manifest"
    if ! collect_pack_entries "$s_src" "$FETCH_DIR" "$s_packs" "$src_manifest"; then
      warn "invalid pack source: $PACK_ERR"
      unreachable=$((unreachable + 1))
      continue
    fi
    cat "$src_manifest" >>"$MANIFEST"

    src_drift=0
    src_missing=0
    while IFS='|' read -r m_src m_dest _; do
      [ -n "$m_src" ] || continue
      if [ ! -f "$DEST/$m_dest" ]; then
        printf '  %smissing%s  %s\n' "$YELLOW" "$OFF" "$m_dest"
        src_missing=$((src_missing + 1))
      elif ! cmp -s "$m_src" "$DEST/$m_dest"; then
        printf '  %sdiffers%s  %s\n' "$YELLOW" "$OFF" "$m_dest"
        src_drift=$((src_drift + 1))
      fi
    done <"$src_manifest"

    total_drift=$((total_drift + src_drift))
    total_missing=$((total_missing + src_missing))
    if [ "$src_drift" -eq 0 ] && [ "$src_missing" -eq 0 ]; then
      ok "  in sync ($RESOLVED_PACK_LIST)"
    fi
  done <"$SOURCES_PLANNED"

  check_collisions "$MANIFEST"

  say ""
  if [ "$unreachable" -gt 0 ]; then
    die "$unreachable pack source(s) unreachable or invalid; cannot confirm workspace is in sync"
  fi
  if [ "$total_drift" -eq 0 ] && [ "$total_missing" -eq 0 ]; then
    ok "in sync with $VERSION"
  else
    say "$total_drift changed locally, $total_missing missing."
    say "${DIM}re-run without --check to install; add --force to overwrite local edits${OFF}"
  fi
  exit 0
fi

# ---------------------------------------------------------------- fetch & validate packs (fail-closed)

while IFS='|' read -r s_src s_ref s_packs; do
  [ -n "$s_src" ] || continue
  if ! fetch_pack_source "$s_src" "$s_ref"; then
    die "$FETCH_ERR"
  fi
  if ! collect_pack_entries "$s_src" "$FETCH_DIR" "$s_packs" "$MANIFEST"; then
    die "$PACK_ERR"
  fi
  printf '%s|%s|%s\n' "$s_src" "$s_ref" "$RESOLVED_PACK_LIST" >>"$SOURCES_RESOLVED"
done <"$SOURCES_PLANNED"

check_collisions "$MANIFEST"

# ---------------------------------------------------------------- install

say "installing agent-personas $VERSION into $DEST/"
if [ -s "$SOURCES_RESOLVED" ]; then
  while IFS='|' read -r s_src s_ref s_packs; do
    [ -n "$s_src" ] || continue
    say "${DIM}pack source: $s_src ($s_ref) -> $s_packs${OFF}"
    if [ "$(classify_source "$s_src")" = "local" ]; then
      warn "saving machine-local path '$s_src' in $SOURCES_FILE (use a Git URL for shared team repos)"
    fi
  done <"$SOURCES_RESOLVED"
fi
say ""

copied=0
skipped=0
while IFS='|' read -r m_src m_dest _; do
  [ -n "$m_src" ] || continue
  target="$DEST/$m_dest"
  mkdir -p "$(dirname "$target")"
  if [ -f "$target" ] && [ "$FORCE" -eq 0 ] && ! cmp -s "$m_src" "$target"; then
    warn "kept your version of $m_dest  ${DIM}(--force to overwrite)${OFF}"
    skipped=$((skipped + 1))
    continue
  fi
  cp "$m_src" "$target"
  case "$target" in
  *.sh) chmod +x "$target" ;;
  esac
  copied=$((copied + 1))
done <"$MANIFEST"
ok "$copied files written${skipped:+, $skipped kept}"

printf '%s\n' "$VERSION" >"$DEST/.personas-version"

if [ -s "$SOURCES_RESOLVED" ]; then
  cp "$SOURCES_RESOLVED" "$SOURCES_FILE"
else
  rm -f "$SOURCES_FILE"
fi

if [ "$MIGRATED_LEGACY" -eq 1 ]; then
  rm -f "$LEGACY_PACKS_FILE"
  if [ -s "$SOURCES_RESOLVED" ]; then
    ok "migrated $LEGACY_PACKS_FILE -> $SOURCES_FILE"
  else
    ok "removed legacy $LEGACY_PACKS_FILE"
  fi
fi

if [ "$REMOVE_SOURCE" -eq 1 ]; then
  if [ "$REMOVED_FOUND" -eq 1 ]; then
    ok "unregistered pack source '$FROM' from $SOURCES_FILE"
  else
    warn "pack source '$FROM' was not recorded in $SOURCES_FILE"
  fi
  remaining_skills=""
  if [ -d "$DEST/skills" ]; then
    for sk_d in "$DEST/skills"/*; do
      [ -d "$sk_d" ] || continue
      sk_name=$(basename "$sk_d")
      if awk -F'|' -v sk="skills/$sk_name/" 'index($2, sk) == 1 { found = 1; exit } END { exit (found ? 0 : 1) }' "$MANIFEST"; then
        continue
      fi
      if [ -n "$remaining_skills" ]; then
        remaining_skills="$remaining_skills, $DEST/skills/$sk_name"
      else
        remaining_skills="$DEST/skills/$sk_name"
      fi
    done
  fi
  if [ -n "$remaining_skills" ]; then
    warn "existing skill files were not deleted; still on disk: $remaining_skills"
  fi
fi

# ---------------------------------------------------------------- vendor links

link_into() {
  vdir="$1"
  mkdir -p "$vdir/agents" "$vdir/commands" "$vdir/skills"
  # depth from the vendor subdir back to the repo root
  up="../.."
  for r in $ROLES; do
    role_pair=$(resolve_role "$r")
    role_file=${role_pair%% *}
    role_cmd=${role_pair#* }
    ln -sfn "$up/$DEST/personas/$role_file.md" "$vdir/agents/$role_file.md"
    ln -sfn "$up/$DEST/commands/$role_cmd.md" "$vdir/commands/$role_cmd.md"
  done
  for s in "$DEST"/skills/*/; do
    [ -d "$s" ] || continue
    name=$(basename "$s")
    ln -sfn "$up/$DEST/skills/$name" "$vdir/skills/$name"
  done
  ok "linked $vdir/ -> $DEST/"
}

case "$VENDOR" in
claude) link_into ".claude" ;;
cursor) link_into ".cursor" ;;
none) say "${DIM}no vendor directory requested${OFF}" ;;
esac

# ---------------------------------------------------------------- profile

say ""
if [ -f "$DEST/profile.md" ]; then
  ok "$DEST/profile.md already exists, kept as is"
else
  cp "$SRC/templates/profile.md" "$DEST/profile.md"
  warn "wrote $DEST/profile.md from the template. It is a stub, not a profile"
fi

# ---------------------------------------------------------------- next steps

cat <<EOF

${GREEN}Done.${OFF} One step left:

  \$EDITOR $DEST/profile.md

Fill in your verification gates, lenses, and the hazards that actually bite here.
Personas read this on every run. Without it, they'll infer what they can from
your workspace and stay generic.

Then try:  /kevin  ·  /santiago  ·  /jake  ·  /holt
Guide:     https://github.com/$REPO/blob/$REF/GUIDE.md
EOF
