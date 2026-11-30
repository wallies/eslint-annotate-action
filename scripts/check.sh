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
#   --only      limit to some of: eslint prettier tsc knip shell dist
#
# Findings print one per line on stdout as `path:line:col: rule message`. Exit 0 clean,
# 1 findings, 2 a setup, usage, tool or git error (also when another tool found something).
# tsc and knip check the whole project in every mode; dist runs only in a full check.
set -uo pipefail

ALL_TOOLS=(eslint prettier tsc knip shell dist)
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
caller_dir=${INIT_CWD:-$PWD}
cd "$root" || exit 2
export NO_COLOR=1 FORCE_COLOR=0

note() { echo "check: $*" >&2; }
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
    for ref in "$default_ref" origin/v3 origin/main; do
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
    abs=$(cd "$caller_dir" && realpath -m -- "$p") || { note "cannot resolve $p"; exit 2; }
    [ -e "$abs" ] || { note "no such file: $p"; exit 2; }
    if [ -d "$abs" ]; then
      # A directory stands for its tracked and untracked (not ignored) files.
      git ls-files -z --cached --others --exclude-standard -- "$abs" >"$scratch/dir" ||
        { note "git ls-files failed for $p"; exit 2; }
      mapfile -d '' -t dir_files <"$scratch/dir"
      files+=("${dir_files[@]}")
    else
      files+=("$(realpath -m --relative-to="$root" -- "$abs")")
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
    "$prettier" --write --ignore-unknown --no-error-on-unmatched-pattern --log-level warn "${targets[@]}" >&2 ||
      { note "prettier --write failed"; return 2; }
  fi
  out=$("$prettier" --list-different --ignore-unknown --no-error-on-unmatched-pattern "${targets[@]}" 2>&1)
  status=$?
  [ "$status" -le 2 ] || { note "prettier failed (exit $status): $out"; return 2; }
  # Syntax errors are findings: `[error] path: SyntaxError: message (line:col)`.
  local found=0 line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [[ "$line" =~ ^\[error\]\ ([^:]+):\ SyntaxError:\ (.*)\ \(([0-9]+):([0-9]+)\)$ ]]; then
      echo "${BASH_REMATCH[1]}:${BASH_REMATCH[3]}:${BASH_REMATCH[4]}: prettier/syntax-error ${BASH_REMATCH[2]}"
      found=1
    elif [[ "$line" =~ ^\[error\] ]]; then
      [ "$status" -eq 2 ] && continue # the summary of a syntax error, or a real failure below
    elif [[ "$line" =~ ^\[warn\] ]]; then
      note "prettier: $line"
    elif [ -e "$line" ]; then
      echo "$line:1:1: prettier/unformatted File is not formatted; run npm run fix"
      found=1
    else
      note "prettier: unexpected output: $line"
      return 2
    fi
  done <<<"$out"
  if [ "$status" -eq 2 ] && [ "$found" -eq 0 ]; then
    note "prettier failed: $out"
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

# dist/ is what the action runs, so it must be the build of src/ as committed.
run_dist() {
  if [ "$mode" != full ]; then
    note "dist runs only in a full check"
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
for t in "${tools[@]}"; do
  case "$t" in
    eslint) run_eslint ;;
    prettier) run_prettier ;;
    tsc) run_tsc ;;
    knip) run_knip ;;
    shell) run_shell ;;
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
