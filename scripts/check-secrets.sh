#!/usr/bin/env bash
# Scan for secrets with gitleaks before they reach GitHub.
#
#   scripts/check-secrets.sh --staged       the staged changes (the pre-commit hook)
#   scripts/check-secrets.sh --range A..B   every commit in A..B (CI: a PR's commits)
#
# Findings print as `path:line:col: gitleaks/<rule> description`, values redacted. Exit 0 clean,
# 1 findings, 2 a setup, usage, config, tool or git error.
#
# Only .gitleaks.toml can allow a finding, so every allowed secret is in one reviewed file:
# inline `gitleaks:allow` comments are ignored, a .gitleaksignore is refused, and the config may
# hold only `[extend] useDefault = true` and [[allowlists]] entries that name their rules and give
# a reason. Before each scan the config must still catch a freshly generated fake token.
set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root" || exit 2
note() { echo "check-secrets: $*" >&2; }

case "${1:-}" in
  --staged) mode=staged ;;
  --range)
    mode=range
    range=${2:-}
    [[ "$range" == *..* ]] || { note "--range needs A..B"; exit 2; }
    ;;
  *)
    sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac

# shellcheck source=scripts/lint-tools.sh
source scripts/lint-tools.sh
if [ ! -x "$GITLEAKS" ]; then
  # The one tool a check may download: a commit hook has no other moment to install it.
  lint_tools_install gitleaks >&2 || { note "cannot install gitleaks"; exit 2; }
fi

config=.gitleaks.toml
[ -f "$config" ] || { note "missing $config"; exit 2; }
if [ -e .gitleaksignore ]; then
  note ".gitleaksignore is not allowed; allowlist the finding in $config with a reason"
  exit 2
fi
if ! problems=$(node scripts/findings.mjs gitleaks-config <"$config"); then
  printf '%s\n' "$problems"
  note "$config may hold only [extend] useDefault = true and [[allowlists]] entries with targetRules and a description"
  exit 2
fi

tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT

# The config must still catch a fake GitHub token, so no allowlist can switch the rules off.
chars=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789
canary=ghp_
for _ in $(seq 36); do canary+=${chars:RANDOM%62:1}; done
# `gitleaks stdin` ignores [[allowlists]], so scan a file with `gitleaks dir`, which applies them.
# Another rule (generic-api-key) may also match the line, so require the github-pat finding itself.
mkdir "$tmp/canary" && printf '%s\n' "$canary" >"$tmp/canary/canary.txt"
"$GITLEAKS" dir "$tmp/canary" --config "$config" --no-banner --redact --log-level error \
  --report-format json --report-path "$tmp/canary.json" >/dev/null 2>&1
if ! grep -q '"RuleID": *"github-pat"' "$tmp/canary.json" 2>/dev/null; then
  note "$config no longer catches a fake GitHub token; check its [[allowlists]]"
  exit 2
fi

# Read attributes from the empty tree, and give every path the `diff` attribute, so neither a
# `-diff`/`binary` attribute nor binary-looking content (a NUL byte) hides a file from the diffs
# gitleaks parses. Keep colour out of those diffs too: gitleaks finds nothing in a coloured diff,
# and color.diff overrides color.ui. The settings go last in GIT_CONFIG_PARAMETERS, where `git -c`
# puts its own, so not even `git -c color.diff=always commit` overrides them.
# GIT_ATTR_SOURCE needs git 2.40 or newer.
printf '* diff\n' >"$tmp/attributes"
GIT_ATTR_SOURCE=$(git hash-object -t tree /dev/null) || { note "git failed"; exit 2; }
export GIT_ATTR_SOURCE
export GIT_CONFIG_PARAMETERS="${GIT_CONFIG_PARAMETERS:+$GIT_CONFIG_PARAMETERS }'color.diff'='never' 'core.attributesFile'='$tmp/attributes'"
git_version=$(git version | sed -nE 's/^git version ([0-9]+)\.([0-9]+).*/\1 \2/p')
read -r git_major git_minor <<<"$git_version"
if [ "${git_major:-0}" -lt 2 ] || { [ "${git_major:-0}" -eq 2 ] && [ "${git_minor:-0}" -lt 40 ]; }; then
  note "git $git_major.$git_minor is older than 2.40: a -diff attribute in .gitattributes can hide a file"
fi

args=(git --config "$config" --no-banner --redact --ignore-gitleaks-allow --log-level error
  --report-format json --report-path "$tmp/report.json" --exit-code 1)
if [ "$mode" = staged ]; then
  # gitleaks reports no leaks, not an error, when git cannot run (no repo, "dubious ownership").
  git rev-parse --git-dir >/dev/null 2>"$tmp/git.err" &&
    git diff --cached --quiet 2>"$tmp/git.err"
  [ $? -le 1 ] || { note "git cannot read the staged changes: $(head -1 "$tmp/git.err")"; exit 2; }
  args+=(--pre-commit --staged)
else
  for ref in "${range%%..*}" "${range##*..}"; do
    if ! git rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then
      note "cannot resolve $ref (fetch with enough depth)"
      exit 2
    fi
  done
  # A merge is scanned as its diff from the first parent, so a secret added while resolving a
  # conflict is found.
  args+=(--log-opts="--diff-merges=first-parent $range")
fi

"$GITLEAKS" "${args[@]}" . 2>"$tmp/stderr"
status=$?
if [ "$status" -gt 1 ] || [ ! -s "$tmp/report.json" ]; then
  note "gitleaks failed (exit $status): $(cat "$tmp/stderr")"
  exit 2
fi
node scripts/findings.mjs gitleaks <"$tmp/report.json"
