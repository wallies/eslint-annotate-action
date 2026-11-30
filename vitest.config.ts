import {defineConfig} from 'vitest/config'

export default defineConfig({
  test: {
    environment: 'node',
    include: ['src/**/*.test.ts'],
    clearMocks: true,
    restoreMocks: true,
    unstubEnvs: true,
    // src/constants.ts skips GitHub Actions auth and uses fixtures when NODE_ENV is 'test'
    env: {NODE_ENV: 'test'},
  },
})
