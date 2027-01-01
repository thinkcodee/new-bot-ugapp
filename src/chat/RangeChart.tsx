import { chartNumber, chartStatus, type ReplyChart } from '../../shared/replyChart'
import { strings } from '../../shared/strings'

type Range = Extract<ReplyChart, { kind: 'range' }>
type Reading = Range['rows'][number]

export function RangeChart({ chart }: { chart: Range }) {
  return (
    <div className="divide-y divide-line px-4 tabular-nums">
      {chart.rows.map((row) => (
        <RangeReading key={row.label} row={row} />
      ))}
    </div>
  )
}

function RangeReading({ row }: { row: Reading }) {
  const words = strings().chat.chart
  const status = chartStatus(row.value, row)
  const position = (value: number) => ((value - row.min) / (row.max - row.min)) * 100
  const start = position(row.low)
  const end = position(row.high)
  const value = chartNumber(row.value)
  return (
    <section className="py-2.5 text-lan data-outside:text-cli" data-outside={status !== 'within' || undefined}>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 leading-snug">
        <div className="flex items-center gap-2">
          <h3 className="text-md text-ink">{row.label}</h3>
          <span className="shrink-0 rounded-full bg-current/10 px-2 py-0.5 text-xs font-medium">{words[status]}</span>
        </div>
        <div className="ml-auto text-right text-sm text-soft">
          <strong className="text-lg text-ink">{value}</strong> {row.unit}
        </div>
      </div>
      <div
        role="meter"
        aria-label={row.label}
        aria-valuemin={row.min}
        aria-valuemax={row.max}
        aria-valuenow={row.value}
        aria-valuetext={`${value} ${row.unit} · ${words[status]}`}
        className="relative mx-1.5 mt-2.5 h-1.5 rounded-full bg-warning/25"
      >
        <span
          className="absolute inset-y-0 rounded-full bg-on-track"
          style={{ left: `${start}%`, width: `${end - start}%` }}
        />
        <span
          className="absolute top-1/2 size-3.5 -translate-1/2 rounded-full border-2 border-surface bg-current"
          style={{ left: `${position(row.value)}%` }}
        />
      </div>
      <div className="mt-1.5 grid grid-cols-[1fr_3fr_1fr] gap-1 text-xs leading-snug text-soft">
        <span aria-hidden="true">{chartNumber(row.min)}</span>
        <span className="text-center">
          {words.reference} {chartNumber(row.low)}–{chartNumber(row.high)} {row.unit}
        </span>
        <span aria-hidden="true" className="text-right">
          {chartNumber(row.max)}
        </span>
      </div>
    </section>
  )
}
