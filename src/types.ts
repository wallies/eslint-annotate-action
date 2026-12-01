import type {ESLint} from 'eslint'

import type {Octokit} from '@octokit/action'
import type {components as WebhookComponents} from '@octokit/openapi-webhooks-types'

// GitHub API types, taken from the Octokit client this action calls, so they always match the
// methods it uses (a separate @octokit/types copy can drift: v18's check_run_id is number | bigint
// while the client's checks.update still takes a number).
type Rest = InstanceType<typeof Octokit>['rest']
type Params<F extends (...args: never[]) => unknown> = NonNullable<Parameters<F>[0]>
type Data<F extends (...args: never[]) => Promise<{data: unknown}>> = Awaited<ReturnType<F>>['data']

export type prFilesParametersType = Params<Rest['pulls']['listFiles']>
export type prFilesResponseType = Awaited<ReturnType<Rest['pulls']['listFiles']>>
export type checkUpdateParametersType = Params<Rest['checks']['update']>
export type checkCreateParametersType = Params<Rest['checks']['create']>
export type pullRequestWebhook = WebhookComponents['schemas']['pull-request-webhook']
export type createCheckRunResponseDataType = Data<Rest['checks']['create']>
export type updateCheckRunResponseDataType = Data<Rest['checks']['update']>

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

type ESLintEntry = ESLint.LintResult

export type ESLintReport = ESLintEntry[]

export interface AnalyzedESLintReport {
  errorCount: number
  warningCount: number
  success: boolean
  markdown: string
  summary: string
  annotations: ChecksUpdateParamsOutputAnnotations[]
}
