#!/usr/bin/env bash
# Static checks, following the shape of Kapiche's static-check contract (docs/static-checks.md).
#
#   scripts/check.sh [--fix] [--only=TOOL[,TOOL...]] [--changed | PATH...]
#
#   (no args)   every tool over the whole repo
#   --changed   the files this branch changed (base: $CHECK_BASE, else the merge base with
#               origin's default branch), plus uncommitted and untracked files
#   PATH...     those files, resolved from the caller's directory
#   --fix       apply deterministic fixes first (eslint --fix, prettier --write, rebuild dist/)
#   --only      limit to some of: eslint prettier tsc knip shell agent dist
#
# Findings print one per line on stdout as `path:line:col: rule message`. Exit 0 clean,
# 1 findings, 2 a setup, usage, tool or git error (also when another tool found something).
# tsc, knip and agent check the whole project in every mode; dist runs only in a full check.
set -uo pipefail

# mapfile -d needs bash 4.4 (macOS ships 3.2: `brew install bash`). Without this guard an older
# bash fails inside a tool function and the run could still end with exit 0.
if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4))); then
  echo "check: needs bash 4.4 or newer, this is $BASH_VERSION" >&2
  exit 2
fi

ALL_TOOLS=(eslint prettier tsc knip shell agent dist)
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P) # -P: the real path, no symlinks
caller_dir=${INIT_CWD:-$PWD}
cd "$root" || exit 2
export NO_COLOR=1 FORCE_COLOR=0

note() { echo "check: $*" >&2; }
# A PATH as the repo-relative path of the file it really is, symlinks resolved, so the tools'
# file patterns (^\.github/workflows/, ...) match. In Node, which the repo needs anyway: BSD
# realpath has no -m or --relative-to. Prints `.` for the root; fails for a path outside the repo
# or one that does not exist.
repo_path() { # repo_path CALLER_DIR PATH
  # shellcheck disable=SC2016 # the single-quoted text is JavaScript; ${p} is a JS template literal
  node -e '
    const fs = require("fs"), path = require("path")
    const [root, from, p] = process.argv.slice(1)
    let real
    try { real = fs.realpathSync(path.resolve(from, p)) } catch { console.error(`no such file: ${p}`); process.exit(2) }
    const rel = path.relative(root, real)
    if (rel === ".." || rel.startsWith(".." + path.sep) || path.isAbsolute(rel)) { console.error(`not in the repo: ${p}`); process.exit(2) }
    console.log(rel || ".")
  ' "$root" "$1" "$2"
}
usage() {
  sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

fix=false
mode=full
only=""
paths=()
for arg in "$@"; do
  case "$arg" in
    --fix) fix=true ;;
    --changed) mode=changed ;;
    --only=*)
      only=${arg#--only=}
      [ -n "$only" ] || { note "--only needs at least one tool"; exit 2; }
      ;;
    -h | --help) usage ;;
    -*) note "unknown option $arg"; usage ;;
    *) paths+=("$arg") ;;
  esac
done
if [ ${#paths[@]} -gt 0 ]; then
  [ "$mode" = changed ] && { note "give --changed or PATHs, not both"; exit 2; }
  mode=paths
fi

tools=()
if [ -n "$only" ]; then
  IFS=, read -ra tools <<<"$only"
  for t in "${tools[@]}"; do
    [[ " ${ALL_TOOLS[*]} " == *" $t "* ]] || { note "unknown tool '$t' in --only"; exit 2; }
  done
else
  tools=("${ALL_TOOLS[@]}")
fi

# ---- File set --------------------------------------------------------------------------------
scratch=$(mktemp -d) || exit 2
trap 'rm -rf "$scratch"' EXIT
files=()
if [ "$mode" = changed ]; then
  base=${CHECK_BASE:-}
  if [ -z "$base" ]; then
    default_ref=$(git rev-parse --abbrev-ref origin/HEAD 2>/dev/null) || default_ref=""
    for ref in "$default_ref" origin/main; do
      [ -n "$ref" ] || continue
      if base=$(git merge-base HEAD "$ref" 2>/dev/null); then break; fi
      base=""
    done
  fi
  if [ -z "$base" ]; then
    note "no merge base with origin's default branch; checking uncommitted and untracked files"
    base=HEAD
  fi
  # -z: NUL-separated names, so a name git would quote (non-ASCII, quotes, tabs) arrives intact.
  git diff -z --name-only --diff-filter=d "$base" -- >"$scratch/changed" || { note "git diff failed"; exit 2; }
  git ls-files -z --others --exclude-standard >>"$scratch/changed" || { note "git ls-files failed"; exit 2; }
  mapfile -d '' -t files < <(sort -zu "$scratch/changed")
elif [ "$mode" = paths ]; then
  for p in "${paths[@]}"; do
    rel=$(repo_path "$caller_dir" "$p" 2> >(sed 's/^/check: /' >&2)) || exit 2
    if [ -d "$rel" ]; then
      # A directory stands for its tracked and untracked (not ignored) files.
      git ls-files -z --cached --others --exclude-standard -- "$rel" >"$scratch/dir" ||
        { note "git ls-files failed for $p"; exit 2; }
      mapfile -d '' -t dir_files <"$scratch/dir"
      for f in "${dir_files[@]}"; do
        [ -e "$f" ] && files+=("$f") # skip tracked files deleted in the work tree
      done
    else
      files+=("$rel")
    fi
  done
fi

# Files of the given extended-regex shape from the file set; in a full check, the given default.
select_files() { # select_files REGEX: NUL-separated, for mapfile -d ''
  local f
  for f in "${files[@]}"; do
    [[ "$f" =~ $1 ]] && [[ ! "$f" =~ ^(dist|node_modules)/ ]] && printf '%s\0' "$f"
  done
}

# The repo's pinned copy of a Node tool: never a global one that npx might find instead.
bin() { # bin NAME
  local path="node_modules/.bin/$1"
  [ -x "$path" ] || { note "missing $path: run npm ci"; return 2; }
  echo "$path"
}

# ---- Tools -----------------------------------------------------------------------------------
# Each prints findings on stdout and returns 0 clean, 1 findings, 2 broken run.

run_eslint() {
  local targets=(.) out status
  if [ "$mode" != full ]; then
    mapfile -d '' -t targets < <(select_files '\.(ts|mts|cts|mjs)$')
    [ ${#targets[@]} -gt 0 ] || return 0
  fi
  local fix_flag=()
  $fix && fix_flag=(--fix)
  local eslint
  eslint=$(bin eslint) || return 2
  out=$("$eslint" --format json --no-warn-ignored "${fix_flag[@]}" "${targets[@]}")
  status=$?
  [ "$status" -le 1 ] || { note "eslint failed (exit $status)"; return 2; }
  node scripts/findings.mjs eslint <<<"$out"
}

run_prettier() {
  local targets=(.) out status
  if [ "$mode" != full ]; then
    mapfile -d '' -t targets < <(select_files '.')
    [ ${#targets[@]} -gt 0 ] || return 0
  fi
  local prettier
  prettier=$(bin prettier) || return 2
  if $fix; then
    # Exit 2 includes a syntax error, which the --list-different pass below reports as a finding.
    "$prettier" --write --ignore-unknown --no-error-on-unmatched-pattern --log-level warn "${targets[@]}" >/dev/null 2>&1
    [ $? -le 2 ] || { note "prettier --write failed"; return 2; }
  fi
  # stdout: the files that are not formatted. stderr: `[error]`/`[warn]` lines. Read apart, so an
  # error line (a bad .prettierrc, a missing plugin) can never pass as a clean run.
  "$prettier" --list-different --ignore-unknown --no-error-on-unmatched-pattern "${targets[@]}" \
    >"$scratch/prettier.out" 2>"$scratch/prettier.err"
  status=$?
  if [ "$status" -gt 2 ]; then
    note "prettier failed (exit $status): $(cat "$scratch/prettier.err")"
    return 2
  fi
  local found=0 broken=0 line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "$line:1:1: prettier/unformatted File is not formatted; run npm run fix"
    found=1
  done <"$scratch/prettier.out"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    # A syntax error is a finding: `[error] path: SyntaxError: message (line:col)`.
    if [[ "$line" =~ ^\[error\]\ (.+):\ SyntaxError:\ (.*)\ \(([0-9]+):([0-9]+)\)$ ]]; then
      echo "${BASH_REMATCH[1]}:${BASH_REMATCH[3]}:${BASH_REMATCH[4]}: prettier/syntax-error ${BASH_REMATCH[2]}"
      found=1
    elif [[ "$line" =~ ^\[error\]\ +(\>\ +)?[0-9]*\ *\| ]]; then
      continue # the code frame printed under a syntax error
    elif [[ "$line" =~ ^\[error\] ]]; then
      note "prettier: $line" # a bad config, a missing plugin, a file it cannot read
      broken=1
    else
      note "prettier: $line" # [warn] lines, Node warnings
    fi
  done <"$scratch/prettier.err"
  if [ "$broken" -eq 1 ] || { [ "$status" -ne 0 ] && [ "$found" -eq 0 ]; }; then
    note "prettier did not run cleanly (exit $status)"
    return 2
  fi
  return "$found"
}

run_tsc() {
  local out status
  local tsc
  tsc=$(bin tsc) || return 2
  out=$("$tsc" --noEmit --pretty false)
  status=$?
  [ "$status" -eq 0 ] && return 0
  local found
  found=$(sed -nE 's/^(.+)\(([0-9]+),([0-9]+)\): error (TS[0-9]+): (.*)$/\1:\2:\3: \4: \5/p' <<<"$out")
  if [ -z "$found" ]; then
    note "tsc failed (exit $status): $out"
    return 2
  fi
  echo "$found"
  tsc_found=true
  return 1
}

run_knip() {
  local out status
  local knip
  knip=$(bin knip) || return 2
  out=$("$knip" --reporter json --no-exit-code --no-progress)
  status=$?
  [ "$status" -eq 0 ] || { note "knip failed (exit $status)"; return 2; }
  node scripts/findings.mjs knip <<<"$out"
}

run_shell() {
  # shellcheck source=scripts/lint-tools.sh
  source scripts/lint-tools.sh
  local tool
  for tool in "$ACTIONLINT" "$SHELLCHECK" "$ZIZMOR"; do
    [ -x "$tool" ] || { note "missing $tool: run npm run lint-tools"; return 2; }
  done
  local workflows scripts result=0 out status
  if [ "$mode" = full ]; then
    # Tracked and untracked (not ignored) files, so a new script is checked before its first commit.
    git ls-files -z --cached --others --exclude-standard '.github/workflows/*.yml' '.github/workflows/*.yaml' \
      >"$scratch/workflows" || { note "git ls-files failed"; return 2; }
    git ls-files -z --cached --others --exclude-standard '*.sh' >"$scratch/scripts" || { note "git ls-files failed"; return 2; }
    mapfile -d '' -t workflows <"$scratch/workflows"
    mapfile -d '' -t scripts <"$scratch/scripts"
  else
    mapfile -d '' -t workflows < <(select_files '^\.github/workflows/.*\.ya?ml$')
    mapfile -d '' -t scripts < <(select_files '\.sh$')
  fi

  if [ ${#workflows[@]} -gt 0 ]; then
    # shellcheck disable=SC2016 # the $e in the format is actionlint's Go template, not shell
    out=$("$ACTIONLINT" -shellcheck "$SHELLCHECK" -no-color \
      -format '{{range $e := .}}{{$e.Filepath}}:{{$e.Line}}:{{$e.Column}}: actionlint/{{$e.Kind}} {{$e.Message}}
{{end}}' \
      "${workflows[@]}")
    status=$?
    case $status in
      0) ;;
      1) printf '%s\n' "$out"; result=1 ;;
      *) note "actionlint failed (exit $status)"; return 2 ;;
    esac

    out=$("$ZIZMOR" --offline --no-progress --format json-v1 "${workflows[@]}" 2>/dev/null)
    status=$?
    if [ "$status" -eq 0 ] || [ "$status" -ge 10 ]; then
      node scripts/findings.mjs zizmor <<<"$out" || { [ $? -eq 1 ] && result=1 || return 2; }
    else
      note "zizmor failed (exit $status)"
      return 2
    fi
  fi

  if [ ${#scripts[@]} -gt 0 ]; then
    out=$("$SHELLCHECK" -f gcc "${scripts[@]}")
    status=$?
    case $status in
      0) ;;
      1) sed -E 's/^(.+):([0-9]+):([0-9]+): [a-z]+: (.*) \[(SC[0-9]+)\]$/\1:\2:\3: \5 \4/' <<<"$out"; result=1 ;;
      *) note "shellcheck failed (exit $status)"; return 2 ;;
    esac
  fi
  return "$result"
}

# What runs automatically in agents, editors and git, against agent-config.lock. --fix never updates
# the lock: that is for a person who has reviewed the change (npm run agent-lock).
run_agent() {
  node scripts/check-agent-config.mjs
}

# dist/ is what the action runs, so it must be the build of src/ as committed.
run_dist() {
  if [ "$mode" != full ]; then
    note "dist runs only in a full check"
    return 0
  fi
  if $tsc_found; then
    note "dist skipped: ncc cannot build while tsc reports type errors"
    return 0
  fi
  # `npm run build`, so this builds exactly as a release does.
  if $fix; then
    npm run --silent build -- -q >&2 || { note "npm run build failed"; return 2; }
    return 0
  fi
  local tmp="$scratch/dist"
  npm run --silent build -- -q -o "$tmp" >&2 || { note "npm run build failed"; return 2; }
  local f found=0 names
  names=$( (ls "$tmp"; ls dist) | sort -u)
  while IFS= read -r f; do
    if ! cmp -s "$tmp/$f" "dist/$f"; then
      echo "dist/$f:1:1: dist/stale differs from a fresh build of src/; run npm run build and commit dist/"
      found=1
    fi
  done <<<"$names"
  return "$found"
}

# ---- Run -------------------------------------------------------------------------------------
needs_node=false
for t in "${tools[@]}"; do [ "$t" != shell ] && needs_node=true; done
if $needs_node && [ ! -d node_modules ]; then
  note "node_modules is missing: run npm ci"
  exit 2
fi

overall=0
tsc_found=false
for t in "${ALL_TOOLS[@]}"; do
  [[ " ${tools[*]} " == *" $t "* ]] || continue # the selected tools, in this order: tsc before dist
  case "$t" in
    eslint) run_eslint ;;
    prettier) run_prettier ;;
    tsc) run_tsc ;;
    knip) run_knip ;;
    shell) run_shell ;;
    agent) run_agent ;;
    dist) run_dist ;;
  esac
  status=$?
  if [ "$status" -eq 2 ]; then
    overall=2
  elif [ "$status" -eq 1 ] && [ "$overall" -eq 0 ]; then
    overall=1
  fi
done
exit "$overall"
