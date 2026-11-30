import {describe, expect, it, vi} from 'vitest'
import getPrFiles from '../getPullRequestFiles'
import constants from '../constants'

describe('get PR files', () => {
  it('returns an array of PR files', async () => {
    const prFilesExpected = [
      '.vscode/settings.json',
      'action.yml',
      'dist/index.js',
      'package-lock.json',
      'package.json',
      'src/constants.ts',
      'src/types.ts',
      'tsconfig.json',
    ]
    const paginate = vi
      .spyOn(constants.octokit, 'paginate')
      .mockResolvedValue(prFilesExpected.map((filename) => ({filename})) as never)

    const options = {owner: 'ataylorme', repo: 'eslint-annotate-action', pull_number: 3}
    const prFiles = await getPrFiles(options)

    expect(paginate).toHaveBeenCalledWith('GET /repos/{owner}/{repo}/pulls/{pull_number}/files', options)
    expect(prFiles).toEqual(prFilesExpected)
  })

  it('rejects when the GitHub API call fails', async () => {
    vi.spyOn(constants.octokit, 'paginate').mockRejectedValue(new Error('Not Found'))

    await expect(getPrFiles({owner: 'o', repo: 'r', pull_number: 1})).rejects.toThrowError('Not Found')
  })
})
