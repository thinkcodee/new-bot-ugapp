import { REPLY_CHART_LANGUAGE } from './replyChart'

type Block = { kind: 'pending'; start: number } | { kind: 'ready'; start: number; end: number; source: string }

export function replyChartBlock(markdown: string): Block | undefined {
  if (!markdown.includes(REPLY_CHART_LANGUAGE)) return
  let open: { marker: string; start: number; body: number; isChart: boolean } | undefined
  for (const line of markdown.matchAll(/^ {0,3}(`{3,}|~{3,})([^\r\n]*)/gm)) {
    const [raw, marker, info] = line
    if (!open) {
      if (marker[0] === '`' && info.includes('`')) continue
      open = { marker, start: line.index, body: line.index + raw.length, isChart: info.trim() === REPLY_CHART_LANGUAGE }
      continue
    }
    if (!marker.startsWith(open.marker) || info.trim()) continue
    if (open.isChart) {
      return {
        kind: 'ready',
        start: open.start,
        end: line.index + raw.length,
        source: markdown.slice(open.body, line.index),
      }
    }
    open = undefined
  }
  if (open?.isChart) return { kind: 'pending', start: open.start }
}
