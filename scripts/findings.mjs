#!/usr/bin/env node
// Turn a tool's JSON output (stdin) into one finding per line, `path:line:col: rule message`,
// with paths relative to the repo root. Used by scripts/check.sh.
//
//   node scripts/findings.mjs eslint|knip|zizmor|gitleaks < tool-output.json
//   node scripts/findings.mjs gitleaks-config < .gitleaks.toml
//
// Exit 0 when there are no findings, 1 when there are, 2 when the input is not the JSON the
// tool should have printed (a crash or a truncated run must never read as clean).
import {readFileSync} from 'node:fs'
import path from 'node:path'

const root = path.resolve(import.meta.dirname, '..')
const rel = (file) => path.relative(root, path.resolve(root, file)) || file
const oneLine = (text) => String(text).replace(/\s+/g, ' ').trim()

const formatters = {
  // eslint --format json: [{filePath, messages: [{ruleId, message, line, column, fatal}]}]
  'eslint'(results) {
    if (!Array.isArray(results)) throw new Error('expected an array of results')
    return results.flatMap((result) =>
      result.messages.map((m) => {
        const rule = m.ruleId ?? (m.fatal ? 'eslint/parse-error' : 'eslint/unknown')
        return `${rel(result.filePath)}:${m.line ?? 1}:${m.column ?? 1}: ${rule} ${oneLine(m.message)}`
      }),
    )
  },

  // knip --reporter json: {issues: [{file, <issue type>: [{name, line, col}], ...}]}
  'knip'(report) {
    if (!Array.isArray(report?.issues)) throw new Error('expected {issues: [...]}')
    const lines = []
    for (const issue of report.issues) {
      for (const [type, entries] of Object.entries(issue)) {
        if (!Array.isArray(entries)) continue
        for (const entry of entries) {
          const name = typeof entry === 'string' ? entry : (entry.name ?? JSON.stringify(entry))
          const line = entry.line ?? 1
          const col = entry.col ?? 1
          lines.push(`${rel(issue.file)}:${line}:${col}: knip/${type} ${oneLine(name)}`)
        }
      }
    }
    return lines
  },

  // gitleaks --report-format json (values redacted): [{File, StartLine, StartColumn, RuleID, Description, Commit}]
  'gitleaks'(leaks) {
    if (!Array.isArray(leaks)) throw new Error('expected an array of leaks')
    return leaks.map((leak) => {
      const commit = leak.Commit ? ` (commit ${leak.Commit.slice(0, 12)})` : ''
      return `${rel(leak.File)}:${leak.StartLine ?? 1}:${leak.StartColumn ?? 1}: gitleaks/${leak.RuleID} ${oneLine(leak.Description)}${commit}`
    })
  },

  // .gitleaks.toml (stdin, not JSON): allow only `[extend] useDefault = true` and
  // `[[allowlists]]` entries that name their rules and give a reason, one value per line.
  'gitleaks-config'(text) {
    const problems = []
    let table = null
    let entry = null
    const finishEntry = () => {
      if (entry && !entry.keys.has('targetRules'))
        problems.push(`${entry.line}: an [[allowlists]] entry must name its rules in targetRules`)
      if (entry && !entry.keys.has('description'))
        problems.push(`${entry.line}: an [[allowlists]] entry must give its reason in description`)
    }
    text.split('\n').forEach((raw, index) => {
      const line = raw.trim()
      const at = index + 1
      if (!line || line.startsWith('#')) return
      if (line === '[extend]' || line === '[[allowlists]]') {
        finishEntry()
        table = line
        entry = line === '[[allowlists]]' ? {line: at, keys: new Set()} : null
        return
      }
      if (line.startsWith('[')) return problems.push(`${at}: only [extend] and [[allowlists]] tables are allowed`)
      // `key = value` split at the first `=` (no regex over the whole line); a bare key is letters only.
      const eq = line.indexOf('=')
      const key = line.slice(0, Math.max(eq, 0)).trim()
      const value = line.slice(eq + 1).trim()
      const isBareKey = key.length > 0 && [...key].every((c) => (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))
      if (eq < 0 || !isBareKey || !value) return problems.push(`${at}: expected a bare key = value on one line`)
      // A ''' or """ string left open runs onto the next lines, which this line-based guard cannot read.
      const opens = (quote) => (value.split(quote).length - 1) % 2 === 1
      if (opens("'''") || opens('"""')) return problems.push(`${at}: multi-line strings are not allowed`)
      if (table === '[extend]') {
        if (key !== 'useDefault' || value !== 'true') problems.push(`${at}: [extend] may only set useDefault = true`)
      } else if (table === '[[allowlists]]') {
        if (
          ![
            'description',
            'targetRules',
            'condition',
            'paths',
            'regexes',
            'regexTarget',
            'stopwords',
            'commits',
          ].includes(key)
        ) {
          problems.push(`${at}: ${key} is not allowed in an [[allowlists]] entry`)
        }
        if (key === 'targetRules' && !/^\[\s*"[a-z0-9-]+"/.test(value))
          problems.push(`${at}: targetRules must name at least one rule`)
        if (value.startsWith('[') && !value.replace(/\s+#.*$/, '').endsWith(']'))
          problems.push(`${at}: arrays must close on the same line`)
        entry.keys.add(key)
      } else {
        problems.push(`${at}: keys must be inside [extend] or [[allowlists]]`)
      }
    })
    finishEntry()
    if (!/^\s*\[extend\]\s*$/m.test(text) || !/^\s*useDefault\s*=\s*true\s*$/m.test(text))
      problems.push('1: [extend] useDefault = true is required')
    return problems.map((p) => `.gitleaks.toml:${p.split(':')[0]}:1: gitleaks/config ${p.slice(p.indexOf(':') + 2)}`)
  },

  // zizmor --format json-v1: [{ident, desc, ignored, locations: [{symbolic, concrete}]}]
  'zizmor'(findings) {
    if (!Array.isArray(findings)) throw new Error('expected an array of findings')
    return findings
      .filter((f) => !f.ignored)
      .map((f) => {
        const primary = f.locations.find((l) => l.symbolic?.kind === 'Primary') ?? f.locations[0]
        const file = primary.symbolic.key.Local?.given_path ?? primary.symbolic.key.Local?.verbatim_path
        const start = primary.concrete.location.start_point
        const note = primary.symbolic.annotation ? `: ${primary.symbolic.annotation}` : ''
        return `${rel(file)}:${start.row + 1}:${start.column + 1}: zizmor/${f.ident} ${oneLine(f.desc + note)}`
      })
  },
}

const tool = process.argv[2]
// Own properties only, so a name like `constructor` cannot reach Object.prototype.
const format = Object.hasOwn(formatters, tool) ? formatters[tool] : undefined
if (!format) {
  console.error(`findings.mjs: unknown tool '${tool}' (expected ${Object.keys(formatters).join(', ')})`)
  process.exit(2)
}

let lines
try {
  const input = readFileSync(0, 'utf8')
  lines = format(tool === 'gitleaks-config' ? input : JSON.parse(input))
} catch (error) {
  console.error(`findings.mjs: cannot read ${tool} output: ${error.message}`)
  process.exit(2)
}
for (const line of lines) console.log(line)
process.exit(lines.length ? 1 : 0)
