# Static checks

This repo's checks follow the shape of Kapiche's shared static-check contract (Kapiche/static-checks
`docs/contract.md`, v1.4.0, with the secrets scan proposed in Kapiche/static-checks#10). That repo
is private and this one is public, so the scripts here are written for this repo from the public
tools and are not vendored copies.

## Commands

| Command                                 | What it does                                                                                                         |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `npm run check`                         | Every tool over the whole repo                                                                                       |
| `npm run check -- --changed`            | ESLint, Prettier and the workflow and shell checks over the files this branch changed; tsc and knip over the project |
| `npm run check -- PATH...`              | The same, over PATHs (resolved from your directory)                                                                  |
| `npm run fix [-- --changed \| PATH...]` | `eslint --fix` and `prettier --write` first (and, in a full run, `npm run build`), then the check                    |
| `--only=TOOL[,TOOL...]`                 | Limits any of the above to `eslint`, `prettier`, `tsc`, `knip`, `shell`, `agent` or `dist`                           |
| `npm run lint-tools`                    | Downloads the pinned actionlint, shellcheck, zizmor and gitleaks binaries (once per machine)                         |
| `npm run agent-lock`                    | Records reviewed changes to agent, editor and script files in `agent-config.lock`                                    |
| `npm run check-secrets`                 | gitleaks over the staged changes (the pre-commit hook runs this)                                                     |

`scripts/check.sh` implements them. The `--changed` base is `$CHECK_BASE`, else the merge base with
origin's default branch (`main`); uncommitted and untracked files count as changed. A directory
given as a PATH stands for its tracked and untracked files. The scripts need bash 4.4 or newer
(macOS ships 3.2: `brew install bash`) and exit 2 on an older one.

Findings print one per line as `path:line:col: rule message`. Exit 0 is clean, 1 is findings, 2 is
a setup, usage, tool or git error (missing `node_modules` or lint binaries, a bad argument, a tool
crash), even when another tool found something.

## Tools

| Tool       | Version                          | Scope                                                                  | Config                           |
| ---------- | -------------------------------- | ---------------------------------------------------------------------- | -------------------------------- |
| ESLint     | `package-lock.json`              | `*.ts` and `*.mjs` outside `dist/` (`src/`, `scripts/`, root)          | `eslint.config.mjs`              |
| Prettier   | `package-lock.json`              | the repo, minus `.prettierignore`                                      | `.prettierrc`, `.prettierignore` |
| tsc        | `package-lock.json`              | the project                                                            | `tsconfig.json`                  |
| knip       | `package-lock.json`              | the project: unused files, exports, types, dependencies                | `knip.jsonc`                     |
| actionlint | `scripts/lint-tools.sh`          | `.github/workflows/`, with shellcheck on `run:`                        | -                                |
| zizmor     | `scripts/lint-tools.sh`          | `.github/workflows/` (offline audits)                                  | -                                |
| shellcheck | `scripts/lint-tools.sh`          | `*.sh`                                                                 | -                                |
| dist       | ncc, `package-lock.json`         | `dist/` must equal a fresh build of `src/` (full check only)           | -                                |
| agent      | `scripts/check-agent-config.mjs` | what runs automatically in agents, editors and git, and hidden Unicode | `agent-config.lock`              |
| gitleaks   | `scripts/lint-tools.sh`          | staged changes; a PR's commits in CI                                   | `.gitleaks.toml`                 |
| trivy      | `scripts/lint-tools.sh`          | CVEs in `package-lock.json`, misconfigurations, secrets (CI)           | `.trivyignore.yaml` if needed    |

`scripts/lint-tools.sh` installs a binary only from an archive whose sha256 matches its table. The
checksums for actionlint, gitleaks and trivy match their releases' checksum files; shellcheck and zizmor
publish none, so their archives were hashed.

## Runtimes

Median of three warm runs, Intel Xeon @ 2.30 GHz, 4 cores, Linux 6.18, Node 26.13.1, 2026-11-30.

| Command                    | Warm   |
| -------------------------- | ------ |
| `check` (all tools)        | 10.6 s |
| `check -- --changed`       | 6.3 s  |
| `check -- src/index.ts`    | 3.8 s  |
| `check -- --only=eslint`   | 2.0 s  |
| `check -- --only=prettier` | 0.6 s  |
| `check -- --only=tsc`      | 1.8 s  |
| `check -- --only=knip`     | 0.9 s  |
| `check -- --only=shell`    | 0.7 s  |
| `check -- --only=dist`     | 4.7 s  |
| `check-secrets` (staged)   | 0.8 s  |

## No warnings, no baseline

Every ESLint rule that is on is an error: `eslint.config.mjs` turns any `warn` from a preset into
`error`. The repo had no findings when the checks were adopted, so there is no baseline: every
finding fails.

## Suppressions

Every suppression names the rule and gives a reason.

- **ESLint**: `// eslint-disable-next-line <rule> -- <reason>`. Enforced by
  `@eslint-community/eslint-comments/no-unlimited-disable` and `require-description`, and unused
  directives are errors.
- **TypeScript**: `// @ts-expect-error <reason>`, never `@ts-ignore`. Enforced by
  `@typescript-eslint/ban-ts-comment`.
- **shellcheck**: `# shellcheck disable=SC2086 # <reason>` on the line before the finding.
- **zizmor**: `# zizmor: ignore[<audit>] <reason>` at the end of a line the finding spans.
- **knip**: an entry in `knip.jsonc` (`ignoreIssues` naming the issue type, `ignoreDependencies`)
  with a comment giving the reason.
- **gitleaks**: an `[[allowlists]]` entry in `.gitleaks.toml` with `targetRules` and a
  `description` giving the reason, matched as narrowly as possible (a path AND the line). Inline
  `gitleaks:allow` comments are ignored and a `.gitleaksignore` is refused, so every allowed
  secret is in that one file. `scripts/check-secrets.sh` also refuses any other table or key in
  the config, and checks before each scan that it still catches a freshly generated fake GitHub
  token. That check guards against mistakes, not against a determined edit: a narrow enough
  allowlist passes it. CI scans a PR's commits with the **base branch's** script and
  `.gitleaks.toml`, so an edit to either takes effect only after it merges. The workflow file
  itself comes from the PR, though, so a PR could still change `check-secrets.yml`: review changes
  to `.gitleaks.toml`, `scripts/check-secrets.sh` and that workflow together. One consequence: a
  new allowlist entry for a false positive goes in its own PR first, before the PR that needs it
  can pass.
- Binary files are scanned too: the script gives every path git's `diff` attribute, so neither a
  `-diff` attribute nor a NUL byte in the content hides a file. Reading attributes only from that
  override needs git 2.40 or newer; with older git (Apple's git 2.39) a `-diff` in
  `.gitattributes` can still hide a file from the pre-commit hook, and the script says so.

## Agent config

`agent-config.lock` records a sha256 of every file that runs, or is read, on its own when an agent,
an editor or git opens the repo: `.claude/`, `.vscode/` and similar directories, MCP, pre-commit and
tool configs, the `package.json` scripts, and `scripts/`. `isLocked` in
`scripts/check-agent-config.mjs` is the full list. A new, changed or removed one is a finding until
someone runs `npm run agent-lock` and commits the lock.

A pull request can update the lock too, and the check runs the pull request's own copy of the
script. So it does not stop a change; it makes sure the change shows up in `agent-config.lock` for a
person to review. The same check finds invisible Unicode characters in every file but `dist/` and
the images.

## Hooks

- **pre-commit** (`.pre-commit-config.yaml`, `pre-commit install` once per clone): gitleaks over
  the staged changes and the agent config check, plus whitespace fixes. The first commit downloads gitleaks. Linux and macOS
  only (the pinned binaries have no Windows build); on Windows, rely on CI's scan.
- **Claude Code** (`.claude/settings.json`): after each Edit or Write, `.claude/hooks/post-edit-check.sh`
  runs `scripts/check.sh --fix` on that file (ESLint and Prettier, plus the shell checks for
  scripts and workflows) and feeds any finding back to the agent. The hook is committed, so it
  runs for anyone who opens this repo in Claude Code.

## Two TypeScript versions

`tsc` is TypeScript 7, installed as `@typescript/native`. The `typescript` package is TypeScript 6
(`@typescript/typescript6`, whose binary is `tsc6`), because typescript-eslint and ncc load its
JavaScript API and typescript-eslint does not accept 7 there. Once it does, go back to a single
`typescript` dependency.

## CI

- `.github/workflows/static-checks.yml` runs `npm run check`. A problem matcher
  (`.github/findings-matcher.json`) turns each finding into an error annotation, and the output runs
  under `::stop-commands::`, so a crafted file name cannot issue a workflow command.
- `.github/workflows/check-secrets.yml` runs `scripts/check-secrets.sh --range` over the commits a
  PR or a push adds, so a secret added and removed again in the same PR is still found. It uses the
  base's script and config (above). When a push's `before` commit is gone (a force-push), it scans
  only the pushed commit and warns.
- `.github/workflows/trivy.yml` runs `trivy fs` over the repo on every PR, on `main` and weekly,
  and fails on a HIGH or CRITICAL finding. `npm run lint-tools -- trivy` installs it locally (it
  is not in the default set: the binary is large).
- A Dependabot PR that changes the bundle (a runtime dependency, ncc or TypeScript) fails
  `dist/stale` until someone runs `npm run build` and commits `dist/`.
- `.github/workflows/nodejs.yml` keeps the unit tests, the build, and the job that runs this action
  on its own ESLint report.

## Differences from the contract

- **The scripts are this repo's own**, not vendored from Kapiche/static-checks, and there is no
  `static-checks.lock`.
- **No suppression report in CI** (contract section 5), and no function-length check (funclens).
- **gitleaks may download itself** the first time the pre-commit hook runs; the other tools never
  download during a check (`npm run lint-tools` installs them).
- **`dist` runs only in a full check.** It rebuilds the bundle (about 5 s), and CI runs the full
  check on every PR.
