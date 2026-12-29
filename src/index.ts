import * as core from '@actions/core'
import eslintJsonReportToJs from './eslintJsonReportToJs'
import getAnalyzedReport from './getAnalyzedReport'
import openStatusCheck from './openStatusCheck'
import closeStatusCheck from './closeStatusCheck'
import addAnnotationsToStatusCheck from './addAnnotationsToStatusCheck'
import getPullRequestChangedAnalyzedReport from './getPullRequestChangedAnalyzedReport'
import addSummary from './addSummary'
import truncateMarkdown from './truncateMarkdown'
import constants from './constants'
const {reportFile, onlyChangedFiles, failOnError, failOnWarning, markdownReportOnStepSummary} = constants

/**
 * Open the check run, or return undefined when the token may not create one. Pull requests from
 * forks get a read-only token, so for them the lint result alone decides whether the action fails.
 */
async function openStatusCheckIfAllowed(): Promise<number | undefined> {
  try {
    return await openStatusCheck()
  } catch (err) {
    const isReadOnlyToken =
      err instanceof Error &&
      'status' in err &&
      err.status === 403 &&
      err.message.includes('Resource not accessible by integration')
    if (!isReadOnlyToken) throw err
    core.warning('The token cannot create a check run (it needs checks: write), so there are no annotations.')
    return undefined
  }
}

async function run(): Promise<void> {
  core.info(`Starting analysis of the ESLint report ${reportFile.replace(/\n/g, ', ')}. Standby...`)
  const reportJS = await eslintJsonReportToJs(reportFile)
  const analyzedReport = onlyChangedFiles
    ? await getPullRequestChangedAnalyzedReport(reportJS)
    : getAnalyzedReport(reportJS)
  const conclusion = analyzedReport.success ? 'success' : 'failure'
  const markdown = markdownReportOnStepSummary ? truncateMarkdown(analyzedReport.markdown) : ''

  core.info(analyzedReport.summary)

  core.setOutput('summary', analyzedReport.summary)
  core.setOutput('errorCount', analyzedReport.errorCount)
  core.setOutput('warningCount', analyzedReport.warningCount)

  // Create a new, in-progress status check
  const checkId = await openStatusCheckIfAllowed()

  // Add all the annotations to the status check
  if (checkId !== undefined) {
    await addAnnotationsToStatusCheck(analyzedReport.annotations, checkId)
  }

  // Add report to job summary
  if (markdownReportOnStepSummary) {
    await addSummary(markdown)
  }

  // Finally, close the GitHub check as completed
  if (checkId !== undefined) {
    await closeStatusCheck(conclusion, checkId, analyzedReport.summary, markdown)
  }

  // Fail the Action if the report analysis conclusions is failure
  if ((failOnWarning || failOnError) && conclusion === 'failure') {
    core.setFailed(`${analyzedReport.errorCount} errors and ${analyzedReport.warningCount} warnings`)
    return
  }
  core.info('ESLint report analysis complete.')
}

run()
  .catch((err: unknown) => {
    core.setFailed((err instanceof Error && err.message) || 'Error creating a status check for the ESLint analysis.')
  })
  // No exit code here: an argument would override the failure that setFailed records.
  .finally(() => process.exit())
