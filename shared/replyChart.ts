import { z } from 'zod'
import { locale } from './language'

export const REPLY_CHART_LANGUAGE = 'nb-chart'
const MAX_CHART_CHARS = 4096
const text = (limit: number) =>
  z
    .string()
    .trim()
    .min(1)
    .max(limit)
    .regex(/^[^\p{Cc}\p{Bidi_Control}]+$/u)
const label = text(18)
const title = text(40)
const unit = text(10)
const reading = z.number().min(Number.MIN_SAFE_INTEGER).max(Number.MAX_SAFE_INTEGER)
const amount = reading.nonnegative()
const detail = text(50)
const caption = text(100)
const hasDistinctLabels = (rows: { label: string }[]) => new Set(rows.map((row) => row.label)).size === rows.length

const metric = z
  .strictObject({ label, unit, value: reading, min: reading, max: reading, low: reading, high: reading })
  .refine(({ min, max, value, low, high }) => min <= low && low < high && high <= max && min <= value && value <= max)
const point = z.strictObject({ label: text(10), value: amount })
const range = z.strictObject({ low: amount, high: amount }).refine(({ low, high }) => low < high)
const quota = z
  .strictObject({ label, used: amount, total: amount.positive() })
  .refine(({ used, total }) => used <= total)
const layer = z.strictObject({
  label,
  detail,
  icon: z.enum(['code', 'package', 'desktop', 'cloud', 'database', 'file']),
  status: z.enum(['ok', 'pending', 'info']),
})
const simulation = z.strictObject({ label: text(12), details: z.array(detail).length(3), caption })

const ReplyChart = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('range'), rows: z.array(metric).min(1).max(3).refine(hasDistinctLabels) }),
  z.strictObject({
    kind: z.literal('trend'),
    title,
    unit,
    points: z.array(point).min(2).max(12).refine(hasDistinctLabels),
    range: range.optional(),
    quota: quota.optional(),
  }),
  z.strictObject({
    kind: z.literal('layers'),
    title,
    rows: z.array(layer).length(3).refine(hasDistinctLabels),
    caption,
    simulation: simulation.optional(),
  }),
])
export type ReplyChart = z.infer<typeof ReplyChart>

export function parseReplyChart(source: string): ReplyChart | undefined {
  if (source.length > MAX_CHART_CHARS) return
  try {
    return ReplyChart.safeParse(JSON.parse(source)).data
  } catch {
    return undefined // Invalid JSON remains visible as a code sample.
  }
}

export function chartNumber(value: number, useGrouping = true) {
  return value.toLocaleString(locale(), {
    useGrouping,
    maximumSignificantDigits: 17,
    notation: value !== 0 && Math.abs(value) < 1e-9 ? 'scientific' : 'standard',
  })
}

export function chartStatus(value: number, range: { low: number; high: number }) {
  if (value < range.low) return 'below'
  if (value > range.high) return 'above'
  return 'within'
}

export function chartRemaining({ used, total }: { used: number; total: number }) {
  const remaining = total - used
  return Number.isInteger(remaining) ? remaining : Number(remaining.toPrecision(15))
}
