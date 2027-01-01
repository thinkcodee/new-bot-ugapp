import { memo, useState } from 'react'
import type { ReplyChart } from '../../shared/replyChart'
import { replyChartText } from '../../shared/replyChartText'
import { strings } from '../../shared/strings'
import { HighlightText } from '../ui/HighlightText'
import { Icon } from '../ui/Icon'
import { LayerChart } from './LayerChart'
import { RangeChart } from './RangeChart'
import { TrendChart } from './TrendChart'

export const ReplyFigure = memo(function ReplyFigure({
  chart,
  tokens,
}: {
  chart: ReplyChart
  tokens?: readonly string[]
}) {
  const [isReading, setReading] = useState(() => {
    if (!tokens) return false
    const text = replyChartText(chart).toLowerCase()
    return tokens.some((token) => text.includes(token.toLowerCase()))
  })
  const words = strings().chat.chart
  const title = chart.kind === 'range' ? words.ranges : chart.title
  const label = isReading ? words.showChart : words.showText
  return (
    <figure
      aria-label={title}
      data-kind={chart.kind}
      className="@container w-[560px] max-w-full overflow-hidden rounded-2xl bg-surface shadow-ring data-[kind=range]:w-[428px]"
    >
      <div hidden={isReading}>
        <Chart chart={chart} />
      </div>
      {isReading && (
        <p className="p-4 text-md whitespace-pre-wrap wrap-anywhere">
          <HighlightText text={replyChartText(chart)} tokens={tokens ?? []} />
        </p>
      )}
      <div className="flex justify-end border-t border-line px-2 py-1 [[data-look]_&]:hidden">
        <button
          type="button"
          className="inline-flex items-center gap-1.5 rounded-md px-2 py-1 text-sm text-soft"
          onClick={() => setReading(!isReading)}
        >
          <Icon name={isReading ? 'chart' : 'table'} size={14} />
          {label}
        </button>
      </div>
    </figure>
  )
})

function Chart({ chart }: { chart: ReplyChart }) {
  switch (chart.kind) {
    case 'range':
      return <RangeChart chart={chart} />
    case 'trend':
      return <TrendChart chart={chart} />
    case 'layers':
      return <LayerChart chart={chart} />
    default:
      return chart satisfies never
  }
}
