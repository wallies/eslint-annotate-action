import {defineConfig} from 'eslint/config'
import eslint from '@eslint/js'
import {configs as tseslintConfigs} from 'typescript-eslint'
import {importX} from 'eslint-plugin-import-x'
import {createTypeScriptImportResolver} from 'eslint-import-resolver-typescript'
import eslintComments from '@eslint-community/eslint-plugin-eslint-comments'
import eslintConfigPrettier from 'eslint-config-prettier'
import globals from 'globals'

const config = defineConfig(
  {
    ignores: ['node_modules/**', 'dist/**', '**/*.js'],
  },
  eslint.configs.recommended,
  importX.flatConfigs.recommended,
  importX.flatConfigs.typescript,
  tseslintConfigs.recommended,
  {
    languageOptions: {
      globals: {
        ...globals.node,
      },
      ecmaVersion: 2024,
      sourceType: 'module',
    },
    settings: {
      'import-x/resolver-next': [createTypeScriptImportResolver({project: './tsconfig.json'})],
    },
  },
  // Suppressions name the rule and give a reason (docs/static-checks.md):
  // `// eslint-disable-next-line <rule> -- <reason>`. typescript-eslint's recommended
  // ban-ts-comment already allows only `// @ts-expect-error <reason>`.
  {
    plugins: {'@eslint-community/eslint-comments': eslintComments},
    linterOptions: {reportUnusedDisableDirectives: 'error'},
    rules: {
      '@eslint-community/eslint-comments/no-unlimited-disable': 'error',
      '@eslint-community/eslint-comments/require-description': 'error',
    },
  },
  // remove any rules that prettier handles for us
  eslintConfigPrettier,
)

// No warning tier: every rule that is on is an error, so a finding always fails `npm run check`.
// New objects, so the presets' own (shared) config objects are left as they are.
const isWarn = (setting) => setting === 'warn' || setting === 1
const toError = (setting) => {
  if (isWarn(setting)) return 'error'
  if (Array.isArray(setting) && isWarn(setting[0])) return ['error', ...setting.slice(1)]
  return setting
}

export default config.map((block) =>
  block.rules
    ? {...block, rules: Object.fromEntries(Object.entries(block.rules).map(([rule, s]) => [rule, toError(s)]))}
    : block,
)
