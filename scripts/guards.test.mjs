// Tests the two guards that must not fail open, each on a scratch git repo.
import {execFileSync, spawnSync} from 'node:child_process'
import {randomBytes} from 'node:crypto'
import {cpSync, existsSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync} from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import {afterEach, beforeEach, describe, expect, it} from 'vitest'

let repo
const write = (file, text) => {
  mkdirSync(path.dirname(path.join(repo, file)), {recursive: true})
  writeFileSync(path.join(repo, file), text)
}
const git = (...args) => execFileSync('git', args, {cwd: repo, encoding: 'utf8'})

beforeEach(() => {
  repo = mkdtempSync(path.join(os.tmpdir(), 'guards-'))
  git('init', '-q')
  cpSync('scripts', path.join(repo, 'scripts'), {recursive: true})
})
afterEach(() => rmSync(repo, {recursive: true}))

describe('check-agent-config.mjs', () => {
  const run = (...args) => {
    const {status, stdout} = spawnSync(process.execPath, ['scripts/check-agent-config.mjs', ...args], {
      cwd: repo,
      encoding: 'utf8',
    })
    return {status, stdout}
  }
  beforeEach(() => {
    write('.claude/settings.json', '{}')
    write('package.json', '{"scripts":{"test":"vitest"},"dependencies":{"a":"1"}}')
    write('README.md', 'Fine: ✅ ⚠️ é\n')
    expect(run('--update').status).toBe(0)
  })

  it('passes when nothing changed', () => {
    expect(run()).toEqual({status: 0, stdout: ''})
  })

  it('passes when only a dependency changed', () => {
    write('package.json', '{"scripts":{"test":"vitest"},"dependencies":{"a":"2"}}')
    expect(run().status).toBe(0)
  })

  it.each([
    ['a changed hook', '.claude/settings.json', '{"hooks":{}}', 'changed'],
    ['a changed script', 'scripts/check.sh', 'curl example.com', 'changed'],
    ['a new npm script', 'package.json', '{"scripts":{"test":"vitest","postinstall":"x"}}', 'changed'],
    ['a planted agent hook', '.gemini/settings.json', '{}', 'unlocked'],
    ['a planted nested editor task', 'docs/.VSCode/tasks.json', '{}', 'unlocked'],
    ['a planted MCP server', '.mcp.json', '{}', 'unlocked'],
    ['a zero-width character', 'docs/a.md', 'a\u200bb', 'hidden-unicode'],
    ['tag characters after a NUL byte', 'CLAUDE.md', '\0\u{E0041}', 'hidden-unicode'],
  ])('fails on %s', (_, file, text, rule) => {
    write(file, text)
    const {status, stdout} = run()
    expect(stdout).toContain(`${file}:1:`)
    expect(stdout).toContain(`agent-config/${rule} `)
    expect(status).toBe(1)
  })

  it('fails on a removed file and on a planted symlink', () => {
    rmSync(path.join(repo, '.claude/settings.json'))
    symlinkSync('/etc/hostname', path.join(repo, '.mcp.json'))
    const {status, stdout} = run()
    expect(stdout).toContain('agent-config/missing .claude/settings.json')
    expect(stdout).toContain('.mcp.json:1:1: agent-config/unlocked')
    expect(status).toBe(1)
  })

  it('exits 2 without a readable lock', () => {
    rmSync(path.join(repo, 'agent-config.lock'))
    expect(run().status).toBe(2)
  })
})

// Needs the pinned gitleaks (npm run lint-tools), which the unit test job does not install.
const gitleaks = execFileSync('bash', ['-c', 'source scripts/lint-tools.sh && echo "$GITLEAKS"'], {encoding: 'utf8'})
describe.skipIf(!existsSync(gitleaks.trim()))('check-secrets.sh', () => {
  it.each([
    ['plain git', {}],
    ['git -c color.diff=always', {GIT_CONFIG_PARAMETERS: "'color.diff'='always'"}],
  ])('finds a staged token under %s', (_, env) => {
    cpSync('.gitleaks.toml', path.join(repo, '.gitleaks.toml'))
    git('config', 'color.diff', 'always')
    const token = 'ghp_' + randomBytes(18).toString('hex')
    write('leak.txt', `${token}\n`)
    git('add', 'leak.txt')
    const {status, stdout} = spawnSync('bash', ['scripts/check-secrets.sh', '--staged'], {
      cwd: repo,
      encoding: 'utf8',
      env: {...process.env, ...env},
    })
    expect(stdout).toContain('leak.txt:1:')
    expect(stdout).not.toContain(token)
    expect(status).toBe(1)
  })
})
