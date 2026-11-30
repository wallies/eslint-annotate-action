import {defineConfig} from 'eslint/config'
import eslint from '@eslint/js'
import {configs as tseslintConfigs} from 'typescript-eslint'
import {importX} from 'eslint-plugin-import-x'
import {createTypeScriptImportResolver} from 'eslint-import-resolver-typescript'
import eslintConfigPrettier from 'eslint-config-prettier'
import globals from 'globals'

export default defineConfig(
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
  // remove any rules that prettier handles for us
  eslintConfigPrettier,
)
