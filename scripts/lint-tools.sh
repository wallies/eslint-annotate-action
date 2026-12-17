#!/usr/bin/env bash
# Pinned, checksum-verified binaries for the checks that have no npm package:
# actionlint, shellcheck and zizmor (workflows and shell scripts), gitleaks (secrets) and trivy
# (dependency CVEs and secrets; installed only when named).
#
#   scripts/lint-tools.sh [TOOL...]   install the named tools (default: all) if missing
#   source scripts/lint-tools.sh      set ACTIONLINT, SHELLCHECK, ZIZMOR, GITLEAKS and TRIVY
#
# Binaries are cached in ${LINT_TOOLS_DIR:-${XDG_CACHE_HOME:-~/.cache}/eslint-annotate-action-tools}
# under <tool>-<version>/. A binary is installed only from an archive whose sha256 matches the
# table below. To upgrade a tool, change its version and all four of its checksums: actionlint,
# gitleaks and trivy publish a checksums file with each release; for shellcheck and zizmor, hash the archives.

ACTIONLINT_VERSION=1.7.12
SHELLCHECK_VERSION=0.11.0
ZIZMOR_VERSION=1.32.0
GITLEAKS_VERSION=8.30.1
TRIVY_VERSION=0.77.0

_tools_dir="${LINT_TOOLS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/eslint-annotate-action-tools}"
ACTIONLINT="$_tools_dir/actionlint-$ACTIONLINT_VERSION/actionlint"
SHELLCHECK="$_tools_dir/shellcheck-$SHELLCHECK_VERSION/shellcheck"
ZIZMOR="$_tools_dir/zizmor-$ZIZMOR_VERSION/zizmor"
GITLEAKS="$_tools_dir/gitleaks-$GITLEAKS_VERSION/gitleaks"
TRIVY="$_tools_dir/trivy-$TRIVY_VERSION/trivy"

# Print "<url> <sha256> <path of the binary inside the archive>" for this machine.
_tool_archive() {
  local os arch key
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    *) echo "lint-tools: no pinned $1 for $(uname -s)" >&2; return 2 ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch=x86_64 ;;
    aarch64 | arm64) arch=arm64 ;;
    *) echo "lint-tools: no pinned $1 for $(uname -m)" >&2; return 2 ;;
  esac
  key="$1-$os-$arch"
  local gh=https://github.com
  case "$key" in
    actionlint-linux-x86_64) echo "$gh/rhysd/actionlint/releases/download/v$ACTIONLINT_VERSION/actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz 8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8 actionlint" ;;
    actionlint-linux-arm64) echo "$gh/rhysd/actionlint/releases/download/v$ACTIONLINT_VERSION/actionlint_${ACTIONLINT_VERSION}_linux_arm64.tar.gz 325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6 actionlint" ;;
    actionlint-darwin-x86_64) echo "$gh/rhysd/actionlint/releases/download/v$ACTIONLINT_VERSION/actionlint_${ACTIONLINT_VERSION}_darwin_amd64.tar.gz 5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644 actionlint" ;;
    actionlint-darwin-arm64) echo "$gh/rhysd/actionlint/releases/download/v$ACTIONLINT_VERSION/actionlint_${ACTIONLINT_VERSION}_darwin_arm64.tar.gz aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f actionlint" ;;
    shellcheck-linux-x86_64) echo "$gh/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION/shellcheck-v$SHELLCHECK_VERSION.linux.x86_64.tar.gz b7af85e41cc99489dcc21d66c6d5f3685138f06d34651e6d34b42ec6d54fe6f6 shellcheck-v$SHELLCHECK_VERSION/shellcheck" ;;
    shellcheck-linux-arm64) echo "$gh/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION/shellcheck-v$SHELLCHECK_VERSION.linux.aarch64.tar.gz 68a8133197a50beb8803f8d42f9908d1af1c5540d4bb05fdfca8c1fa47decefc shellcheck-v$SHELLCHECK_VERSION/shellcheck" ;;
    shellcheck-darwin-x86_64) echo "$gh/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION/shellcheck-v$SHELLCHECK_VERSION.darwin.x86_64.tar.gz c2c15e08df0e8fbc374c335b230a7ee958c313fa5714817a59aa59f1aa594f51 shellcheck-v$SHELLCHECK_VERSION/shellcheck" ;;
    shellcheck-darwin-arm64) echo "$gh/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION/shellcheck-v$SHELLCHECK_VERSION.darwin.aarch64.tar.gz 339b930feb1ea764467013cc1f72d09cd6b869ebf1013296ba9055ab2ffbd26f shellcheck-v$SHELLCHECK_VERSION/shellcheck" ;;
    zizmor-linux-x86_64) echo "$gh/zizmorcore/zizmor/releases/download/v$ZIZMOR_VERSION/zizmor-x86_64-unknown-linux-gnu.tar.gz bb110cc765eca9cd7efb2e284a956be5974c60027b0970f16397d86208a9957b zizmor" ;;
    zizmor-linux-arm64) echo "$gh/zizmorcore/zizmor/releases/download/v$ZIZMOR_VERSION/zizmor-aarch64-unknown-linux-gnu.tar.gz cb152b207f815116d7fa1c1ee4614f61578803351395052908095e79adfd9fd0 zizmor" ;;
    zizmor-darwin-x86_64) echo "$gh/zizmorcore/zizmor/releases/download/v$ZIZMOR_VERSION/zizmor-x86_64-apple-darwin.tar.gz 6983143c719ada6845a69cc4dd2bacc215f971662fecd8bbd2678388e5ce5969 zizmor" ;;
    zizmor-darwin-arm64) echo "$gh/zizmorcore/zizmor/releases/download/v$ZIZMOR_VERSION/zizmor-aarch64-apple-darwin.tar.gz 6efed18c4539a663fd3c851a2be9533fd8456c4e646d9416206da059154a0d3c zizmor" ;;
    gitleaks-linux-x86_64) echo "$gh/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb gitleaks" ;;
    gitleaks-linux-arm64) echo "$gh/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/gitleaks_${GITLEAKS_VERSION}_linux_arm64.tar.gz e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 gitleaks" ;;
    gitleaks-darwin-x86_64) echo "$gh/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/gitleaks_${GITLEAKS_VERSION}_darwin_x64.tar.gz dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709 gitleaks" ;;
    gitleaks-darwin-arm64) echo "$gh/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/gitleaks_${GITLEAKS_VERSION}_darwin_arm64.tar.gz b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5 gitleaks" ;;
    trivy-linux-x86_64) echo "$gh/aquasecurity/trivy/releases/download/v$TRIVY_VERSION/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6 trivy" ;;
    trivy-linux-arm64) echo "$gh/aquasecurity/trivy/releases/download/v$TRIVY_VERSION/trivy_${TRIVY_VERSION}_Linux-ARM64.tar.gz fd74c0251b136a68532f1cdbe38c3a52c2da1b4f11b0b81f643babfbc36ca595 trivy" ;;
    trivy-darwin-x86_64) echo "$gh/aquasecurity/trivy/releases/download/v$TRIVY_VERSION/trivy_${TRIVY_VERSION}_macOS-64bit.tar.gz 80418b41b3371b2013a28d438f6051e0d430ba6619a71efb4bcb423b367fdfd7 trivy" ;;
    trivy-darwin-arm64) echo "$gh/aquasecurity/trivy/releases/download/v$TRIVY_VERSION/trivy_${TRIVY_VERSION}_macOS-ARM64.tar.gz 83a0ed9b360e31c07b9bdfed3dadea01136f83fbe3b7f6f57112b2aa033783c5 trivy" ;;
    *) echo "lint-tools: unknown tool $1" >&2; return 2 ;;
  esac
}

_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# Install one tool if its binary is missing. Runs in a subshell so the EXIT trap cleans up.
_install_tool() (
  set -euo pipefail
  local tool=$1 dest=$2 spec url sha member tmp
  [ -x "$dest" ] && return 0
  spec=$(_tool_archive "$tool")
  read -r url sha member <<<"$spec"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  echo "lint-tools: downloading $tool from $url" >&2
  # Explicit checks: set -e does not apply here when the caller runs this under `||`.
  # --retry covers the 5xx a release download sometimes gets.
  if ! curl -fsSL --retry 3 --retry-all-errors --connect-timeout 20 --max-time 300 -o "$tmp/archive.tar.gz" "$url"; then
    echo "lint-tools: download failed: $url" >&2
    exit 2
  fi
  if [ "$(_sha256 "$tmp/archive.tar.gz")" != "$sha" ]; then
    echo "lint-tools: sha256 mismatch for $url" >&2
    exit 2
  fi
  tar -xzf "$tmp/archive.tar.gz" -C "$tmp" "$member" || exit 2
  mkdir -p "$(dirname "$dest")"
  install -m 0755 "$tmp/$member" "$dest"
)

lint_tools_install() {
  local tool status=0
  [ $# -gt 0 ] || set -- actionlint shellcheck zizmor gitleaks
  for tool in "$@"; do
    case "$tool" in
      actionlint) _install_tool actionlint "$ACTIONLINT" || status=2 ;;
      shellcheck) _install_tool shellcheck "$SHELLCHECK" || status=2 ;;
      zizmor) _install_tool zizmor "$ZIZMOR" || status=2 ;;
      gitleaks) _install_tool gitleaks "$GITLEAKS" || status=2 ;;
      trivy) _install_tool trivy "$TRIVY" || status=2 ;;
      *) echo "lint-tools: unknown tool $tool" >&2; status=2 ;;
    esac
  done
  return "$status"
}

# Executed rather than sourced: install the requested tools.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  lint_tools_install "$@"
fi
