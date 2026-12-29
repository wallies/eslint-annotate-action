# ESLint Annotate from Report JSON

## Version `4.0.3`

## Description

Analyzes an ESLint a report JSON file and posts the results.

On `pull_request` annotates the pull request diff with warnings and errors

![image](./assets/eslint-annotate-action-pr-error-example.png)

On `push` creates a `ESLint Report Analysis` with a summary of errors and warnings, including links to the line numbers of the violations.

![image](./assets/eslint-annotate-action-push-report-example.png)

## Why another ESLint action?

The others I tried to use ran ESLint in NodeJS themselves. With this action, I can take an ESLint report generated from the command line and process the results.

This allows for more flexibility on how ESLint is run. This action is agnostic enough to handle different configurations, extensions, etc. across projects without making assumptions on how ESLint should be run.

## Inputs

| Name                              | Description                                                                                                                                                                                                         | Required | Default Value            |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- | ------------------------ |
| `GITHUB_TOKEN`                    | Token for creating the check run. Needs the `checks: write` permission. Don't also set `GITHUB_TOKEN` under `env:` for this step, its job or the workflow: the action refuses to run when the token is given twice. | No       | `${{ github.token }}`    |
| `report-json`                     | Path or [glob pattern](https://github.com/actions/toolkit/tree/main/packages/glob) to locate the ESLint report JSON file. Use multiple lines to specify multiple glob patterns.                                     | No       | `eslint_report.json`     |
| `only-pr-files`                   | On the `pull_request` event, only annotate (and count) files changed in the pull request. Other events always cover every file in the report.                                                                       | No       | `true`                   |
| `fail-on-warning`                 | Fail the check run and the action when ESLint reports warnings. When `true`, errors also fail the action, whatever `fail-on-error` says.                                                                            | No       | `false`                  |
| `fail-on-error`                   | Fail the action when ESLint reports errors. When `false` (and `fail-on-warning` is `false`), the action passes but the check run it creates still fails.                                                            | No       | `true`                   |
| `check-name`                      | The name of the GitHub check run created.                                                                                                                                                                           | No       | `ESLint Report Analysis` |
| `markdown-report-on-step-summary` | Add a markdown report of the errors and warnings to the step summary and to the check run's details.                                                                                                                | No       | `false`                  |

## Outputs

| Name           | Description                                                                                          |
| -------------- | ---------------------------------------------------------------------------------------------------- |
| `summary`      | A short description of the error and warning count                                                   |
| `errorCount`   | The number of ESLint errors, counting only pull request changed files when `only-pr-files` applies   |
| `warningCount` | The number of ESLint warnings, counting only pull request changed files when `only-pr-files` applies |

## When the action fails

- ESLint reported errors (or warnings), as `fail-on-error` and `fail-on-warning` say.
- No file matches `report-json`, for example because ESLint crashed before writing it.
- A GitHub API call failed. The one exception is a token that may not create a check run, as in pull requests from forks: the action then warns, adds no annotations, and passes or fails on the lint result alone.

## Usage Example

In `.github/workflows/nodejs.yml`:

```yml
name: Example NodeJS Workflow

on: [pull_request]

jobs:
  node_test:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      checks: write # the action creates a check run with the annotations
      pull-requests: read # the action lists the pull request's changed files

    steps:
      - uses: actions/checkout@v6
      - name: Setup Node
        uses: actions/setup-node@v7
        with:
          node-version: 24
          cache: 'npm'
      - name: Install Node Dependencies
        run: npm ci
        env:
          CI: TRUE
      - name: Save Code Linting Report JSON
        # npm script for ESLint
        # eslint --output-file eslint_report.json --format json src
        # See https://eslint.org/docs/user-guide/command-line-interface#options
        run: npm run lint:report
        # Continue to the next step even if this fails
        continue-on-error: true
      - name: Annotate Code Linting Results
        uses: wallies/eslint-annotate-action@865603e09f1763896279eb90e889da9f22c5f5a0 # v4.0.3
        with:
          report-json: 'eslint_report.json'
      # OPTIONAL: save a copy of the usage report for download or use in another job
      # - name: Upload ESLint report
      #   uses: actions/upload-artifact@v7
      #   with:
      #     name: eslint_report.json
      #     path: eslint_report.json
      #     retention-days: 5
```

## Development

```sh
npm ci
npm run lint-tools   # once per machine: pinned actionlint, shellcheck, zizmor and gitleaks
npm run check        # every static check; npm run check -- --changed for this branch's files
npm run fix          # eslint --fix, prettier --write and a dist/ rebuild, then the check
npm test
```

[docs/static-checks.md](docs/static-checks.md) lists the tools, suppressions and hooks. Commit
`dist/` with any change to `src/`: CI fails when it differs from a fresh build.
