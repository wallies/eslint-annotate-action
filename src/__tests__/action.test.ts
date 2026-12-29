// Runs the built action, dist/index.js, as a runner does, against a local stand-in for the GitHub
// API. `npm run build` first after changing src/. The exit code is what passes or fails a step.
import {spawn} from 'node:child_process'
import fs from 'node:fs'
import http from 'node:http'
import type {AddressInfo} from 'node:net'
import os from 'node:os'
import path from 'node:path'
import {afterEach, beforeEach, describe, expect, it} from 'vitest'

type ApiRequest = {method: string; url: string; body: {conclusion?: string; output?: {text?: string}}}
type ApiResponse = {status: number; body: unknown}

let dir: string
let workspace: string
let requests: ApiRequest[]
let respond: (request: ApiRequest) => ApiResponse | undefined
let servers: http.Server[]

async function listen(server: http.Server): Promise<string> {
  servers.push(server)
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve))
  return `http://127.0.0.1:${(server.address() as AddressInfo).port}`
}

function writeReport(errorCount: number) {
  const messages = Array.from({length: errorCount}, (_, i) => ({
    ruleId: 'no-undef',
    severity: 2,
    message: 'x is not defined',
    line: i + 1,
    column: 1,
  }))
  const report = [{filePath: `${workspace}/src/a.ts`, messages, errorCount, warningCount: 0}]
  fs.writeFileSync(path.join(workspace, 'eslint_report.json'), JSON.stringify(report))
}

async function runAction(env: Record<string, string> = {}, event: object = {}) {
  const apiUrl = await listen(
    http.createServer((req, res) => {
      let body = ''
      req.on('data', (chunk) => (body += chunk))
      req.on('end', () => {
        const request = {method: req.method ?? '', url: req.url ?? '', body: body ? JSON.parse(body) : {}}
        requests.push(request)
        const files = request.url.includes('/files') ? [{filename: 'src/a.ts'}] : undefined
        const response = respond(request) ?? {status: 200, body: files ?? {id: 1}}
        res.writeHead(response.status, {'content-type': 'application/json'})
        res.end(JSON.stringify(response.body))
      })
    }),
  )
  for (const file of ['output', 'summary']) fs.writeFileSync(path.join(dir, file), '')
  fs.writeFileSync(path.join(dir, 'event.json'), JSON.stringify(event))

  // Only these variables, so the machine's own proxy or GITHUB_* settings cannot change a result.
  const child = spawn(process.execPath, [path.resolve('dist/index.js')], {
    cwd: workspace,
    env: {
      'GITHUB_ACTION': 'test',
      'GITHUB_ACTIONS': 'true',
      'GITHUB_API_URL': apiUrl,
      'GITHUB_EVENT_PATH': path.join(dir, 'event.json'),
      'GITHUB_OUTPUT': path.join(dir, 'output'),
      'GITHUB_REPOSITORY': 'o/r',
      'GITHUB_SHA': 'abc',
      'GITHUB_STEP_SUMMARY': path.join(dir, 'summary'),
      'GITHUB_WORKSPACE': workspace,
      'INPUT_GITHUB_TOKEN': 'not-a-real-token',
      'INPUT_REPORT-JSON': 'eslint_report.json',
      ...env,
    },
  })
  let output = ''
  child.stdout.on('data', (chunk) => (output += chunk))
  child.stderr.on('data', (chunk) => (output += chunk))
  const exitCode = await new Promise<number | null>((resolve, reject) => {
    child.on('error', reject)
    child.on('close', resolve)
  })
  return {exitCode, output}
}

const readOnlyToken = ({method}: ApiRequest) =>
  method === 'POST' ? {status: 403, body: {message: 'Resource not accessible by integration'}} : undefined
const pullRequest = {pull_request: {number: 1, head: {sha: 'abc'}}}

beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'eslint-annotate-'))
  workspace = path.join(dir, 'workspace')
  fs.mkdirSync(workspace)
  requests = []
  respond = () => undefined
  servers = []
})

afterEach(() => {
  for (const server of servers) {
    server.closeAllConnections()
    server.close()
  }
  fs.rmSync(dir, {recursive: true})
})

describe('the exit code', () => {
  it('is 0 when there are no lint errors', async () => {
    writeReport(0)
    expect((await runAction()).exitCode).toBe(0)
    expect(requests.at(-1)?.body.conclusion).toBe('success')
  })

  it('is 1 when there are lint errors', async () => {
    writeReport(2)
    expect((await runAction()).exitCode).toBe(1)
    expect(requests.at(-1)?.body.conclusion).toBe('failure')
  })

  it('is 0 when there are lint errors but fail-on-error is off', async () => {
    writeReport(2)
    expect((await runAction({'INPUT_FAIL-ON-ERROR': 'false'})).exitCode).toBe(0)
  })

  it('is 1 when there are lint errors and a read-only token, as in a pull request from a fork', async () => {
    writeReport(2)
    respond = readOnlyToken
    const {exitCode, output} = await runAction({}, pullRequest)
    expect(output).toContain('::error::2 errors and 0 warnings')
    expect(exitCode).toBe(1)
  })

  it('is 0 when there are no lint errors and a read-only token', async () => {
    writeReport(0)
    respond = readOnlyToken
    const {exitCode, output} = await runAction({}, pullRequest)
    expect(output).toContain('::warning::The token cannot create a check run')
    expect(exitCode).toBe(0)
  })

  it.each(['POST', 'PATCH'])('is 1 when a %s to the check run fails for another reason', async (method) => {
    writeReport(0)
    respond = (request) => (request.method === method ? {status: 422, body: {message: 'Invalid'}} : undefined)
    expect((await runAction()).exitCode).toBe(1)
  })

  it('is 1 when the report is missing', async () => {
    const {exitCode, output} = await runAction()
    expect(output).toContain('could not be resolved')
    expect(exitCode).toBe(1)
    expect(requests).toEqual([])
  })
})

it.each([
  ['push', {}],
  ['pull request', pullRequest],
])('fits a long markdown report in the check run on a %s', async (_, event) => {
  writeReport(600)
  await runAction({'INPUT_MARKDOWN-REPORT-ON-STEP-SUMMARY': 'true'}, event)
  const last = requests.at(-1)?.body
  expect(last?.conclusion).toBe('failure')
  expect(last?.output?.text).toContain('...summary too long, truncated.')
  expect(Buffer.byteLength(last?.output?.text ?? '')).toBeLessThanOrEqual(65535)
})

it('keeps workflow commands in a file name out of the log', async () => {
  const report = [{filePath: 'x\n::stop-commands::pwn\r##[error]forged', messages: [], errorCount: 0, warningCount: 0}]
  fs.writeFileSync(path.join(workspace, 'eslint_report.json'), JSON.stringify(report))
  const {output} = await runAction()
  expect(output).toContain('Analyzing x ::stop-commands::pwn')
  expect(output).not.toMatch(/^::stop-commands::/m)
  expect(output).not.toContain('##[')
})

describe('a .env file in the workspace', () => {
  it('cannot send the token through a proxy', async () => {
    let proxied = 0
    const proxy = http.createServer((_, res) => {
      proxied++
      res.writeHead(502).end()
    })
    proxy.on('connect', (_, socket) => {
      proxied++
      socket.destroy()
    })
    const proxyUrl = await listen(proxy)
    writeReport(0)
    fs.writeFileSync(
      path.join(workspace, '.env'),
      `HTTP_PROXY=${proxyUrl}\nHTTPS_PROXY=${proxyUrl}\nNODE_TLS_REJECT_UNAUTHORIZED=0\n`,
    )

    // An https URL that nothing listens on: the action must fail to connect, not use the proxy.
    const {exitCode} = await runAction({GITHUB_API_URL: 'https://127.0.0.1:1'})
    expect(proxied).toBe(0)
    expect(exitCode).toBe(1)
  })

  it('cannot switch the action into a test mode', async () => {
    writeReport(2)
    fs.writeFileSync(path.join(workspace, '.env'), 'NODE_ENV=test\n')
    expect((await runAction()).exitCode).toBe(1)
    expect(requests[0]?.url).toBe('/repos/o/r/check-runs')
  })
})

it('ignores NODE_ENV=test set by the job', async () => {
  writeReport(2)
  expect((await runAction({NODE_ENV: 'test'})).exitCode).toBe(1)
  expect(requests[0]?.url).toBe('/repos/o/r/check-runs')
})
