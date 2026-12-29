#!/usr/bin/env node
// Guard what runs on its own when a coding agent, an editor or git opens this repo, and the text
// agents read. A pull request that plants a hook, or changes one, fails until agent-config.lock
// records it, so the change is in the diff for a person to review.
//
//   node scripts/check-agent-config.mjs            check
//   node scripts/check-agent-config.mjs --update   record the current files, after reviewing them
//
// Locked files are found by where they are, not by parsing them. `isLocked` below is the list. The
// lock holds a `<sha256>  <path>` line for each, hash first: after a path like check-secrets.sh,
// gitleaks takes a hash for an API key. The hash is of the whole file, except package.json, where only the scripts are hashed, so a
// dependency bump is not a change.
//
// Findings print as `path:line:col: rule message`. Exit 0 clean, 1 findings, 2 a usage, git or lock
// error. Files are read, never run.
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {lstatSync, readFileSync, readlinkSync, writeFileSync} from 'node:fs'

const lockFile = 'agent-config.lock'

// Directories that agents, editors and git hooks read, at any depth. Lower case: macOS and Windows
// open .Claude as .claude.
const guardedDirs = new Set(
  (
    '.agents .amazonq .augment .claude .claude-plugin .clinerules .codex .continue .cursor .devcontainer ' +
    '.gemini .githooks .husky .junie .kiro .lefthook .opencode .roo .vscode .windsurf .zed'
  ).split(' '),
)
const guardedFiles = [
  /^\.(mcp|lsp|devcontainer)\.json$/,
  /^opencode\.jsonc?$/,
  /\.code-workspace$/,
  /^\.pre-commit-config\.ya?ml$/,
  /^\.?lefthook(-local)?\.(ya?ml|toml|json)$/,
  /^\.(npmrc|yarnrc|yarnrc\.yml|gitattributes|gitmodules|env|envrc)$/,
  // Code the edit hook runs through eslint, prettier and knip, and npm test through vitest
  /\.config\.[cm]?[jt]s$/,
  /^\.?(prettierrc|eslintrc|knip)(\..+)?$/,
  /^package\.json$/,
]
// The scripts that the hooks and npm scripts call; tests run only through `npm test`.
const isScript = (file) => file.startsWith('scripts/') && !file.endsWith('.test.mjs')

function isLocked(file) {
  const parts = file.toLowerCase().split('/')
  const name = parts.pop()
  return parts.some((dir) => guardedDirs.has(dir)) || guardedFiles.some((re) => re.test(name)) || isScript(file)
}

// Characters a reviewer cannot see but an agent reads: format and control characters (zero-width,
// bidi, tags), fillers, variation selectors and line separators. Tab and line breaks are fine, and
// so is U+FE0F straight after an emoji.
const hidden =
  /[\p{Cf}\p{Zl}\p{Zp}\u115F\u1160\u3164\uFFA0]|\u034F|[\uFE00-\uFE0E]|[\u{E0100}-\u{E01EF}]|(?!\t|\n|\r)\p{Cc}|(?<!\p{Emoji_Presentation}|\p{Extended_Pictographic})\uFE0F/gu
// Generated or binary files. Everything else is scanned, so no file name or NUL byte hides text.
const isScanned = (file) => !file.startsWith('dist/') && !/^assets\/[^/]+\.png$/.test(file)

function fail(message) {
  console.error(`check-agent-config: ${message}`)
  process.exit(2)
}

function hash(file, stat) {
  let content = stat.isSymbolicLink() ? `symlink ${readlinkSync(file)}` : readFileSync(file)
  if (file.split('/').pop() === 'package.json' && !stat.isSymbolicLink()) {
    try {
      // The scripts, and the settings of the git hook tools that read package.json
      const {
        scripts = null,
        husky = null,
        'simple-git-hooks': simpleGitHooks = null,
        'lint-staged': lintStaged = null,
        'pre-commit': preCommit = null,
      } = JSON.parse(content)
      content = JSON.stringify([scripts, husky, simpleGitHooks, lintStaged, preCommit])
    } catch {
      // Not JSON: hash it as it is
    }
  }
  return createHash('sha256').update(content).digest('hex')
}

const args = process.argv.slice(2)
if (args.length > 1 || (args.length === 1 && args[0] !== '--update')) fail('usage: check-agent-config.mjs [--update]')

let files
try {
  process.chdir(execFileSync('git', ['rev-parse', '--show-toplevel'], {encoding: 'utf8'}).replace(/\n$/, ''))
  // Tracked and untracked (not ignored) files, so a planted file is found before it is committed.
  files = execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'], {encoding: 'utf8'})
} catch (error) {
  fail(`git failed: ${error.message}`)
}

const findings = []
const printable = (text) => text.replace(/[^\x20-\x7e]/gu, (c) => `\\u{${c.codePointAt(0).toString(16)}}`)
const report = (file, line, column, rule, message) =>
  findings.push(`${printable(file)}:${line}:${column}: agent-config/${rule} ${message}`)

const current = new Map()
for (const file of [...new Set(files.split('\0').filter(Boolean))].sort()) {
  const stat = lstatSync(file, {throwIfNoEntry: false})
  if (!stat || stat.isDirectory()) continue // deleted in the work tree, or a submodule
  if (isLocked(file)) current.set(printable(file), hash(file, stat))
  if (stat.isSymbolicLink() || !isScanned(file)) continue
  readFileSync(file, 'utf8')
    .split('\n')
    .forEach((text, index) => {
      for (const match of text.matchAll(hidden)) {
        const code = match[0].codePointAt(0).toString(16).toUpperCase().padStart(4, '0')
        report(file, index + 1, match.index + 1, 'hidden-unicode', `Invisible character U+${code}`)
      }
    })
}

if (args[0] === '--update') {
  writeFileSync(lockFile, [...current].map(([file, digest]) => `${digest}  ${file}\n`).join(''))
  console.error(`check-agent-config: recorded ${current.size} files in ${lockFile}`)
} else {
  let locked
  try {
    const lines = readFileSync(lockFile, 'utf8').split('\n').filter(Boolean)
    locked = new Map(
      lines.map((line) => {
        const [, digest, file] = /^([0-9a-f]{64}) {2}(.+)$/.exec(line) ?? fail(`bad line in ${lockFile}: ${line}`)
        return [file, digest]
      }),
    )
  } catch (error) {
    fail(`cannot read ${lockFile}: ${error.message}`)
  }
  const fix = 'Review it, then run npm run agent-lock'
  for (const [file, digest] of current) {
    if (!locked.has(file))
      report(file, 1, 1, 'unlocked', `Runs or is read automatically, and is not in ${lockFile}. ${fix}`)
    else if (locked.get(file) !== digest) report(file, 1, 1, 'changed', `Differs from ${lockFile}. ${fix}`)
  }
  for (const file of locked.keys()) {
    if (!current.has(file)) report(lockFile, 1, 1, 'missing', `${file} is locked but gone. ${fix}`)
  }
}

for (const finding of findings) console.log(finding)
process.exit(findings.length ? 1 : 0)
