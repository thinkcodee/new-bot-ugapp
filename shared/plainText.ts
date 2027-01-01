import { readableReply } from './replyChartText'

/** One line of plain text from a reply: mentions and links keep their label, Markdown markers go. */
export const plainText = (markdown: string) =>
  readableReply(markdown)
    .replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/[*_`#>|]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
