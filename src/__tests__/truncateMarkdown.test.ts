import {describe, expect, it} from 'vitest'
import truncateMarkdown from '../truncateMarkdown'

describe('truncateMarkdown', () => {
  it('leaves a report at the limit alone', () => {
    const markdown = 'a'.repeat(65535)
    expect(truncateMarkdown(markdown)).toBe(markdown)
  })

  it.each(['a', 'é', '⏎', '😀'])('fits a long report of %s in 65535 bytes without splitting a character', (char) => {
    const truncated = truncateMarkdown(char.repeat(65536))
    expect(Buffer.byteLength(truncated)).toBeLessThanOrEqual(65535)
    expect(truncated).toContain('...summary too long, truncated.')
    expect(truncated).not.toContain('\uFFFD')
  })
})
