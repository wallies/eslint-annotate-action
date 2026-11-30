import type {ESLint} from 'eslint'

// https://www.npmjs.com/package/@octokit/types
import type {Endpoints} from '@octokit/types'
import type {components as WebhookComponents} from '@octokit/openapi-webhooks-types'

// GitHub Octokit Types
export type prFilesParametersType = Endpoints['GET /repos/{owner}/{repo}/pulls/{pull_number}/files']['parameters']
export type prFilesResponseType = Endpoints['GET /repos/{owner}/{repo}/pulls/{pull_number}/files']['response']
export type checkUpdateParametersType = Endpoints['PATCH /repos/{owner}/{repo}/check-runs/{check_run_id}']['parameters']
export type checkCreateParametersType = Endpoints['POST /repos/{owner}/{repo}/check-runs']['parameters']
export type pullRequestWebhook = WebhookComponents['schemas']['pull-request-webhook']
export type createCheckRunResponseDataType = Endpoints['POST /repos/{owner}/{repo}/check-runs']['response']['data']
export type updateCheckRunResponseDataType =
  Endpoints['PATCH /repos/{owner}/{repo}/check-runs/{check_run_id}']['response']['data']

// Custom Types

// https://developer.github.com/v3/checks/runs/#list-check-run-annotations
export interface ChecksUpdateParamsOutputAnnotations {
  path: string
  start_line: number
  end_line: number
  start_column?: number
  end_column?: number
  annotation_level: 'notice' | 'warning' | 'failure'
  message: string
  title?: string
  raw_details?: string
}

export interface ESLintMessage {
  ruleId: string
  severity: number
  message: string
  line: number
  column: number
  nodeType: string | null
  endLine?: number
  endColumn?: number | null
  fix?: {
    range: number[]
    text: string
  }
  messageId?: string
}

export type ESLintEntry = ESLint.LintResult

export type ESLintReport = ESLintEntry[]

export interface AnalyzedESLintReport {
  errorCount: number
  warningCount: number
  success: boolean
  markdown: string
  summary: string
  annotations: ChecksUpdateParamsOutputAnnotations[]
}

export interface RollupReport {
  errorCount: number
  warningCount: number
  success: boolean
  markdown: string
  summary: string
  annotations: ChecksUpdateParamsOutputAnnotations[]
  reports: AnalyzedESLintReport[]
}

export interface FileSet {
  name: string
  files: ESLintEntry[]
}
