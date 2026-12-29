import {defineConfig} from 'vitest/config'

export default defineConfig({
  test: {
    environment: 'node',
    include: ['src/**/*.test.ts', 'scripts/**/*.test.mjs'],
    clearMocks: true,
    restoreMocks: true,
    unstubEnvs: true,
    // The runner environment src/constants.ts reads at import time. Set here, not in src/, so
    // nothing in the shipped action can switch it into a test mode.
    env: {
      'GITHUB_ACTION': 'test',
      'GITHUB_TOKEN': 'not-a-real-token',
      'GITHUB_REPOSITORY': 'wallies/eslint-annotate-github-action',
      'GITHUB_SHA': '8e80ec28fec6ef9763aacbabb452bcb5d92315ca',
      'GITHUB_EVENT_PATH': '', // in CI, the real event would replace GITHUB_SHA with the PR's head
      'INPUT_REPORT-JSON': 'src/__tests__/eslintReport-3-errors.json',
    },
  },
})
