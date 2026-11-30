import {beforeEach, describe, expect, it, vi} from 'vitest'
import type {ESLintReport} from '../types'

const state = vi.hoisted(() => ({
  pullRequest: {number: 7} as {number: number} | false,
  changedFiles: [] as string[],
}))

vi.mock('../constants', async (importOriginal) => {
  const actual = (await importOriginal<typeof import('../constants')>()).default
  return {
    default: {
      ...actual,
      GITHUB_WORKSPACE: '/workspace',
      onlyChangedFiles: true,
      get pullRequest() {
        return state.pullRequest
      },
    },
  }
})

vi.mock('../getPullRequestFiles', () => ({
  default: vi.fn(async () => state.changedFiles),
}))

// The module under test reads `pullRequest` from constants once at import time,
// so load a fresh copy after setting state for each test.
async function load() {
  vi.resetModules()
  return {
    getPullRequestChangedAnalyzedReport: (await import('../getPullRequestChangedAnalyzedReport')).default,
    getPullRequestFiles: (await import('../getPullRequestFiles')).default,
  }
}

function lintResult(filePath: string, errorCount: number): ESLintReport[number] {
  return {
    filePath,
    messages: Array.from({length: errorCount}, (_, i) => ({
      ruleId: 'no-var',
      severity: 2 as const,
      message: `error ${i}`,
      line: i + 1,
      column: 1,
    })),
    suppressedMessages: [],
    errorCount,
    fatalErrorCount: 0,
    warningCount: 0,
    fixableErrorCount: 0,
    fixableWarningCount: 0,
    usedDeprecatedRules: [],
  }
}

describe('getPullRequestChangedAnalyzedReport', () => {
  beforeEach(() => {
    state.pullRequest = {number: 7}
    state.changedFiles = ['src/changed.ts']
  })

  it('only reports files changed in the pull request', async () => {
    const {getPullRequestChangedAnalyzedReport, getPullRequestFiles} = await load()
    const report = await getPullRequestChangedAnalyzedReport([
      lintResult('/workspace/src/changed.ts', 2),
      lintResult('/workspace/src/untouched.ts', 5),
    ])

    expect(getPullRequestFiles).toHaveBeenCalledWith(expect.objectContaining({pull_number: 7}))
    expect(report.errorCount).toBe(2)
    expect(report.success).toBe(false)
    expect(report.annotations.map((a) => a.path)).toEqual(['src/changed.ts', 'src/changed.ts'])
    expect(report.summary).toContain('in pull request changed files')
  })

  it('succeeds when only files outside the pull request have errors', async () => {
    const {getPullRequestChangedAnalyzedReport} = await load()
    const report = await getPullRequestChangedAnalyzedReport([lintResult('/workspace/src/untouched.ts', 5)])

    expect(report.errorCount).toBe(0)
    expect(report.success).toBe(true)
    expect(report.annotations).toEqual([])
  })

  it('throws outside of a pull request event', async () => {
    state.pullRequest = false
    const {getPullRequestChangedAnalyzedReport, getPullRequestFiles} = await load()

    await expect(getPullRequestChangedAnalyzedReport([])).rejects.toThrowError(
      'Cannot analyze pull request changed files outside of a pull request event.',
    )
    expect(getPullRequestFiles).not.toHaveBeenCalled()
  })
})
