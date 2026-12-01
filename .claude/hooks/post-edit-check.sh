#!/usr/bin/env bash
# PostToolUse hook for Edit and Write: fix and check the one edited file with scripts/check.sh,
# so the agent sees a lint, format or workflow finding while the edit is fresh. Findings go to
# stderr with exit 2, which Claude Code feeds back to the agent; anything else exits 0.
set -u
root="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
input=$(cat)
file=$(printf '%s' "$input" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{console.log(JSON.parse(s).tool_input?.file_path??"")}catch{console.log("")}})')
[ -n "$file" ] && [ -f "$file" ] || exit 0
case "$file" in
  "$root"/*) ;;
  *) exit 0 ;;
esac
case "$file" in
  "$root"/dist/* | "$root"/node_modules/*) exit 0 ;;
esac

tools=eslint,prettier
case "$file" in
  *.sh | "$root"/.github/workflows/*) tools=$tools,shell ;;
esac
out=$("$root/scripts/check.sh" --fix --only="$tools" "$file" 2>&1)
status=$?
if [ "$status" -eq 1 ]; then
  {
    echo "scripts/check.sh found problems in the file you just edited:"
    printf '%s\n' "$out"
  } >&2
  exit 2
elif [ "$status" -ne 0 ]; then
  # Not a finding, but the agent should know the file was not checked (exit 2 reaches it).
  echo "scripts/check.sh could not check $file (exit $status): $out" >&2
  exit 2
fi
exit 0
