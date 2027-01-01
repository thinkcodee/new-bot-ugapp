import { chartNumber, chartRemaining, chartStatus, parseReplyChart, type ReplyChart } from './replyChart'
import { replyChartBlock } from './replyChartBlock'
import { strings } from './strings'

export function replyChartText(chart: ReplyChart) {
  const words = strings().chat.chart
  const digits = (value: number) => chartNumber(value, false)
  function reference({ low, high }: { low: number; high: number }, unit: string) {
    return `${words.reference} ${digits(low)}–${digits(high)} ${unit}`
  }
  switch (chart.kind) {
    case 'range':
      return chart.rows
        .map((row) =>
          [
            row.label,
            digits(row.value),
            row.unit,
            words[chartStatus(row.value, row)],
            reference(row, row.unit),
            `${words.scale} ${digits(row.min)}–${digits(row.max)} ${row.unit}`,
          ].join(' '),
        )
        .join('\n')
    case 'trend': {
      const { title, range, points, quota, unit } = chart
      const lines = [title]
      if (range) lines.push(reference(range, unit))
      for (const { label, value } of points) lines.push(`${label} ${digits(value)} ${unit}`)
      if (quota)
        lines.push(
          `${quota.label} · ${words.used} ${digits(quota.used)} / ${digits(quota.total)} ${unit} · ${words.remaining} ${digits(chartRemaining(quota))} ${unit}`,
        )
      return lines.join('\n')
    }
    case 'layers': {
      const { title, rows, caption, simulation } = chart
      const lines = [title, ...rows.map((row) => `${row.label} · ${row.detail}`), caption]
      if (simulation)
        lines.push(
          words.simulate(simulation.label),
          ...rows.map((row, index) => `${row.label} · ${simulation.details[index]}`),
          simulation.caption,
        )
      return lines.join('\n')
    }
    default:
      return chart satisfies never
  }
}

export function readableReply(markdown: string) {
  const block = replyChartBlock(markdown)
  return project(markdown, block)
}

export function readableStream(markdown: string) {
  const block = replyChartBlock(markdown)
  if (block?.kind === 'pending') return markdown.slice(0, block.start)
  return project(markdown, block)
}

function project(markdown: string, block: ReturnType<typeof replyChartBlock>) {
  if (block?.kind !== 'ready') return markdown
  const chart = parseReplyChart(block.source)
  if (!chart) return markdown
  return markdown.slice(0, block.start) + replyChartText(chart) + markdown.slice(block.end)
}
