import { useId, useState } from 'react'
import type { ReplyChart } from '../../shared/replyChart'
import { strings } from '../../shared/strings'
import { Icon } from '../ui/Icon'
import { Segmented } from '../ui/Segmented'

type Layers = Extract<ReplyChart, { kind: 'layers' }>
type Layer = Layers['rows'][number]

export function LayerChart({ chart }: { chart: Layers }) {
  const [isSimulating, setSimulating] = useState(false)
  const simulation = isSimulating ? chart.simulation : undefined
  const words = strings().chat.chart
  const id = useId()
  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-2 px-3 pt-3 @sm:px-5 @sm:pt-4">
        <h3 className="text-base @sm:text-lg">{chart.title}</h3>
        {chart.simulation && (
          <div className="max-w-full [&>div]:max-w-full [&>div]:bg-side [&_button]:aria-pressed:font-medium [&_button]:h-auto [&_button]:min-h-7 [&_button]:px-2 [&_button]:py-1 [&_button]:first:shrink-0">
            <Segmented
              label={chart.title}
              options={[
                { id: 'current', label: words.current },
                { id: 'simulation', label: words.simulate(chart.simulation.label) },
              ]}
              value={simulation ? 'simulation' : 'current'}
              onChange={(choice) => setSimulating(choice === 'simulation')}
            />
          </div>
        )}
      </div>
      <div aria-live="polite">
        <div className="relative isolate my-4 grid auto-rows-fr @sm:my-5">
          <LayerBackdrop id={id} />
          {chart.rows.map((row, index) => (
            <LayerRow key={row.label} row={row} id={id} simulated={simulation?.details[index]} />
          ))}
        </div>
        <div className="mx-3 flex items-start gap-2 border-t border-line py-3 text-sm text-soft @sm:mx-5 @sm:text-md">
          <span className="mt-0.5 shrink-0">
            <Icon name={simulation ? 'check' : 'info'} size={16} />
          </span>
          <span>
            {simulation && <b className="mr-2 text-lan">{words.simulate(simulation.label)}</b>}
            {simulation?.caption ?? chart.caption}
          </span>
        </div>
      </div>
    </>
  )
}

function LayerBackdrop({ id }: { id: string }) {
  return (
    <svg aria-hidden="true" className="absolute inset-y-0 -z-10 h-full w-1/2 text-ink">
      <defs>
        <linearGradient id={`${id}-face`} x2="1" y2=".85">
          <stop stopColor="var(--color-white)" stopOpacity=".45" />
          <stop offset=".4" stopColor="var(--color-white)" stopOpacity=".16" />
          <stop offset=".8" stopColor="var(--color-white)" stopOpacity="0" />
          <stop offset="1" stopColor="var(--color-black)" stopOpacity=".1" />
        </linearGradient>
        <linearGradient id={`${id}-edge`}>
          <stop stopOpacity=".24" />
          <stop offset=".04" stopColor="var(--color-white)" stopOpacity=".23" />
          <stop offset=".1" stopOpacity=".09" />
          <stop offset=".46" stopOpacity=".18" />
          <stop offset=".5" stopOpacity=".04" />
          <stop offset=".54" stopOpacity=".31" />
          <stop offset=".93" stopOpacity=".27" />
          <stop offset="1" stopOpacity=".19" />
        </linearGradient>
        <pattern id={`${id}-dots`} width="14" height="14" patternUnits="userSpaceOnUse">
          <circle cx="7" cy="7" r="1" fill="currentColor" opacity=".07" />
        </pattern>
      </defs>
      <rect width="100%" height="100%" fill={`url(#${id}-dots)`} />
      <g stroke="currentColor" strokeDasharray="3 4" opacity=".26">
        {[15, 28, 62, 75].map((position) => (
          <line key={position} x1={`${position}%`} x2={`${position}%`} y1="17%" y2="83%" />
        ))}
      </g>
    </svg>
  )
}

function LayerRow({ row, id, simulated }: { row: Layer; id: string; simulated?: string }) {
  const status = simulated ? 'ok' : row.status
  return (
    <div className="flex min-h-[68px] items-center py-1.5 pr-3 first-of-type:z-20 last:-z-1 @sm:min-h-[82px] @sm:pr-4">
      <div
        aria-hidden="true"
        data-status={status}
        className="relative flex w-1/2 shrink-0 items-center justify-end data-[status=info]:text-accent data-[status=ok]:text-added data-[status=pending]:text-warning"
      >
        <svg
          className="absolute left-0 h-[74px] w-full @sm:h-[96px]"
          viewBox="-126 -43 282 100"
          preserveAspectRatio="none"
        >
          <path d={EDGE} fill="currentColor" />
          <path d={EDGE} fill={`url(#${id}-edge)`} />
          <path d={PLATE} fill="currentColor" />
          <path d={PLATE} fill={`url(#${id}-face)`} stroke="var(--color-white)" strokeOpacity=".56" />
          <path d={PLATE} transform="scale(.91 .86)" fill="none" stroke="var(--color-white)" strokeOpacity=".3" />
          <path
            d="M-86 16l12 5m5 2 3 1.2"
            stroke="var(--color-white)"
            strokeWidth="2.3"
            strokeLinecap="round"
            opacity=".7"
          />
          <g stroke="var(--color-white)" strokeWidth="3" strokeLinejoin="round" strokeLinecap="round" fill="none">
            <LayerIcon icon={row.icon} />
          </g>
        </svg>
        {status === 'pending' && (
          <span className="absolute left-[10%] bottom-5 rounded-full bg-warning p-0.5 text-white ring-2 ring-surface @sm:bottom-7">
            <Icon name="clock" size={16} />
          </span>
        )}
        <span className="size-1.5 shrink-0 rounded-full bg-current ring-4 ring-current/15" />
        <span className="mr-2 h-px w-[6%] bg-current opacity-75 @sm:w-[9%]" />
      </div>
      <div className="min-w-0 text-md leading-snug @sm:text-base">
        <div className="font-semibold">{row.label}</div>
        <div
          data-status={status}
          className="mt-1 text-sm text-soft data-[status=ok]:text-lan data-[status=pending]:text-cli @sm:text-md"
        >
          {simulated ?? row.detail}
        </div>
      </div>
    </div>
  )
}

const PLATE = 'M-94-6L-11-39Q0-43 11-39L94-6Q108 0 94 6L11 39Q0 43-11 39L-94 6Q-108 0-94-6Z'
const EDGE =
  'M-101 0Q-101 3-94 6L-11 39Q0 43 11 39L94 6Q101 3 101 0V13Q101 17 94 20L11 53Q0 57-11 53L-94 20Q-101 17-101 13Z'

function LayerIcon({ icon }: { icon: Layer['icon'] }) {
  switch (icon) {
    case 'code':
      return (
        <path
          d="M-15-13-28 0l13 13M15-13 28 0 15 13M6-22-6 22"
          transform="matrix(1.08 .4 -.98 .47 0 0)"
          strokeWidth="5"
        />
      )
    case 'package':
      return <path d="M0-21 23-11V9L0 20-23 9v-20ZM-23-11 0 0l23-11M0 0v20M-11-16 12-6v8" />
    case 'desktop':
      return (
        <g transform="matrix(1 .38 -.9 .46 0 -1)" strokeWidth="3.6">
          <rect x="-24" y="-21" width="48" height="34" rx="4" />
          <path d="M0 14v9m-12 0h24M-22 5h44" />
        </g>
      )
    case 'cloud':
      return <path d="M-16 13a11 11 0 0 1-1-22 17 17 0 0 1 32 2 10 10 0 0 1 1 20Z" />
    case 'database':
      return (
        <>
          <ellipse cy="-12" rx="20" ry="7" />
          <path d="M-20-12v24c0 10 40 10 40 0v-24M-20 0c0 10 40 10 40 0" />
        </>
      )
    case 'file':
      return <path d="M-14-20H5l10 10v30h-29ZM5-20v10h10M-7-1H7M-7 8H4" />
    default:
      return icon satisfies never
  }
}
