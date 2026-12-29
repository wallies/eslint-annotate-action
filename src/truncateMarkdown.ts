// GitHub rejects a check run whose output text is over 65535. Count bytes, which are never fewer
// than characters, so the limit holds for non-ASCII lint messages too.
const maxBytes = 65535
const notice = '\n\n...summary too long, truncated.'

/**
 * Shorten a markdown report to fit in a check run
 * @param markdown the full markdown report
 */
export default function truncateMarkdown(markdown: string): string {
  const bytes = Buffer.from(markdown)
  if (bytes.length <= maxBytes) return markdown

  let end = maxBytes - Buffer.byteLength(notice)
  // Step back over UTF-8 continuation bytes, so a character is never cut in half
  while ((bytes[end] & 0xc0) === 0x80) end--
  return bytes.subarray(0, end).toString() + notice
}
