import { useId, useState } from 'react'
import { chartNumber, chartRemaining, chartStatus, type ReplyChart } from '../../shared/replyChart'
import { strings } from '../../shared/strings'

type Trend = Extract<ReplyChart, { kind: 'trend' }>

export function TrendChart({ chart }: { chart: Trend }) {
  const [selection, setSelection] = useState<number>()
  const peak = Math.max(...chart.points.map((point) => point.value))
  const index =
    selection !== undefined && chart.points[selection]
      ? selection
      : chart.points.findIndex((point) => point.value === peak)
  const point = chart.points[index]
  const status = chart.range && chartStatus(point.value, chart.range)
  const words = strings().chat.chart
  return (
    <div className="space-y-4 p-4 tabular-nums @sm:p-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="text-lg">{chart.title}</h3>
        {chart.range && (
          <span className="text-sm text-soft">
            <span className="mr-1.5 inline-block h-2.5 w-4 rounded-sm bg-on-track/25" />
            {words.reference} {chartNumber(chart.range.low)}–{chartNumber(chart.range.high)} {chart.unit}
          </span>
        )}
      </div>
      <div role="status" className="flex flex-wrap items-baseline gap-x-2 leading-tight">
        <span className="text-md text-soft">{point.label}</span>
        <span className="text-md text-soft">
          <strong className="text-2xl text-ink">{chartNumber(point.value)}</strong> {chart.unit}
        </span>
        {status && (
          <span className="text-sm text-lan data-outside:text-cli" data-outside={status !== 'within' || undefined}>
            {words[status]}
          </span>
        )}
      </div>
      <TrendPlot
        chart={chart}
        selected={index}
        onSelect={setSelection}
        ceiling={axisCeiling(Math.max(peak, chart.range?.high ?? 0))}
      />
      {chart.quota && <Quota quota={chart.quota} unit={chart.unit} />}
    </div>
  )
}

function axisCeiling(maximum: number) {
  if (maximum === 0) return 1
  const order = 10 ** Math.floor(Math.log10(maximum))
  const step = maximum > 5 * order ? order * 2 : order / 2
  if (step === 0) return maximum
  return Number((Math.ceil(maximum / step) * step).toPrecision(3))
}

interface PlotProps {
  chart: Trend
  selected: number
  onSelect: (index: number) => void
  ceiling: number
}

function TrendPlot({ chart, selected, onSelect, ceiling }: PlotProps) {
  const width = `min(5rem, ${100 / chart.points.length}%)`
  const isDense = chart.points.length > 7 || chart.points.some((point) => point.label.length > 4)
  return (
    <div className="flex items-start gap-1.5 pt-1 pb-7 text-xs text-soft">
      <div aria-hidden="true" className="flex h-36 max-w-[25%] flex-col justify-between text-right leading-none">
        <span className="-translate-y-1/2">{chartNumber(ceiling)}</span>
        <span>{chartNumber(ceiling / 2)}</span>
        <span className="translate-y-1/2">0</span>
      </div>
      <div className="relative flex h-36 min-w-0 flex-1 justify-between">
        <Series chart={chart} selected={selected} ceiling={ceiling} width={width} />
        {chart.points.map(({ label, value }, index) => {
          const isOutside = chart.range && chartStatus(value, chart.range) !== 'within'
          const reading = `${label} · ${chartNumber(value)} ${chart.unit}`
          return (
            <button
              key={label}
              type="button"
              aria-label={reading}
              title={reading}
              aria-pressed={index === selected}
              onClick={() => onSelect(index)}
              className="group/point relative rounded-sm focus-visible:outline-2 focus-visible:outline-link active:scale-none aria-pressed:font-semibold aria-pressed:text-ink"
              style={{ width }}
            >
              <span
                className="absolute left-1/2 size-2 -translate-1/2 rounded-full bg-lan ring-2 ring-surface group-aria-pressed/point:size-3 group-aria-pressed/point:outline-4 group-aria-pressed/point:outline-lan/20 data-outside:bg-cli data-outside:group-aria-pressed/point:outline-cli/20"
                data-outside={isOutside || undefined}
                style={{ top: `${100 - (value / ceiling) * 100}%` }}
              />
              {!isDense && <span className="absolute inset-x-0 top-full mt-2.5 truncate">{label}</span>}
            </button>
          )
        })}
        {isDense && (
          <div aria-hidden="true" className="absolute inset-x-0 top-full mt-2.5 flex justify-between gap-3">
            <span className="truncate">{chart.points[0].label}</span>
            <span className="truncate">{chart.points.at(-1)?.label}</span>
          </div>
        )}
      </div>
    </div>
  )
}

function Series({ chart, selected, ceiling, width }: Omit<PlotProps, 'onSelect'> & { width: string }) {
  const fill = useId()
  const left = (index: number) => (index / (chart.points.length - 1)) * 100
  const top = (value: number) => 100 - (value / ceiling) * 100
  const path = 'M' + chart.points.map((point, index) => `${left(index)} ${top(point.value)}`).join('L')
  return (
    <svg
      className="pointer-events-none absolute left-1/2 h-full -translate-x-1/2 overflow-visible"
      style={{ width: `calc(100% - ${width})` }}
      viewBox="0 0 100 100"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <defs>
        <linearGradient id={fill} x1="0" x2="0" y1="0" y2="1">
          <stop stopColor="var(--color-on-track)" stopOpacity=".26" />
          <stop offset="1" stopColor="var(--color-on-track)" stopOpacity="0" />
        </linearGradient>
      </defs>
      {chart.range && (
        <rect
          y={top(chart.range.high)}
          width="100"
          height={((chart.range.high - chart.range.low) / ceiling) * 100}
          className="fill-on-track/15"
        />
      )}
      <path
        d="M0 0H100M0 50H100M0 100H100"
        className="stroke-soft/30"
        strokeDasharray="3 4"
        vectorEffect="non-scaling-stroke"
      />
      <path d={`${path}V100H0Z`} fill={`url(#${fill})`} />
      <path
        d={`M${left(selected)} ${top(chart.points[selected].value)}V100`}
        className="stroke-soft"
        strokeDasharray="3 4"
        vectorEffect="non-scaling-stroke"
      />
      <path
        d={path}
        fill="none"
        className="stroke-lan"
        strokeWidth="2.5"
        strokeLinejoin="round"
        vectorEffect="non-scaling-stroke"
      />
    </svg>
  )
}

function Quota({ quota, unit }: { quota: NonNullable<Trend['quota']>; unit: string }) {
  const words = strings().chat.chart
  return (
    <div className="space-y-2.5 border-t border-line pt-4">
      <div className="flex flex-wrap justify-between gap-2 font-semibold">
        <span>{quota.label}</span>
        <span>
          {words.remaining} {chartNumber(chartRemaining(quota))} {unit}
        </span>
      </div>
      <div
        role="meter"
        aria-label={quota.label}
        aria-valuenow={quota.used}
        aria-valuemin={0}
        aria-valuemax={quota.total}
        className="h-2 rounded-full bg-bubble"
      >
        <div className="h-full rounded-full bg-link" style={{ width: `${(quota.used / quota.total) * 100}%` }} />
      </div>
      <div className="flex flex-wrap justify-between gap-1 text-sm text-soft">
        <span>
          {words.used} {chartNumber(quota.used)} {unit}
        </span>
        <span>
          {words.total} {chartNumber(quota.total)} {unit}
        </span>
      </div>
    </div>
  )
}
