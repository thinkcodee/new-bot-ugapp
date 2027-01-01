import { MAIN_BOT } from '../../shared/bot'
import { BotAvatar } from '../bot/BotAvatar'
import { Icon } from '../ui/Icon'
import computer from './computer.svg'
import handset from './handset.svg'
import { type Connection, connectionLabel } from './phoneStatus'

const icons = { local: 'wifi', remote: 'remote', offline: 'unlink', off: 'off', pair: 'plus' } as const

export function PhoneDiagram({
  connection,
  isAndroid = false,
}: {
  connection: Connection | 'pair'
  isAndroid?: boolean
}) {
  return (
    <div
      aria-hidden
      data-state={connection}
      className="flex h-[94px] items-center justify-center gap-[11px] text-muted data-[state=pair]:text-link data-[state=local]:text-lan data-[state=remote]:text-remote max-[650px]:zoom-80 [@media(max-height:650px)]:zoom-80"
    >
      <div className="relative flex h-[84px] w-[135px] shrink-0 items-center justify-center pb-1">
        <img alt="" src={computer} className="absolute inset-0 size-full drop-shadow-sm" />
        <div className="relative">
          <BotAvatar size={47} bot={MAIN_BOT} animated={false} />
        </div>
      </div>
      <span className="flex items-center gap-2 before:w-7 before:border-t-2 before:border-dotted before:border-muted/50 after:w-7 after:border-t-2 after:border-dotted after:border-muted/50">
        <span className="grid w-[26px] place-items-center">
          <Icon name={icons[connection]} size={23} />
        </span>
      </span>
      <span
        data-offline={connection === 'off' || connection === 'offline' || undefined}
        className="w-[49px] shrink-0 saturate-[.62] drop-shadow-sm data-offline:opacity-80 data-offline:grayscale"
      >
        <PhoneImage isAndroid={isAndroid} />
      </span>
    </div>
  )
}

export function PhoneImage({ isAndroid }: { isAndroid: boolean }) {
  return (
    <span aria-hidden className="relative block">
      <img src={handset} alt="" className="block w-full" draggable={false} />
      <span
        data-android={isAndroid || undefined}
        className="absolute top-[5.5%] left-1/2 h-[3.85%] w-[27.5%] -translate-x-1/2 rounded-full bg-black data-android:w-[7%]"
      />
    </span>
  )
}

export function PhoneStatus({ connection }: { connection: Connection }) {
  return (
    <span
      data-state={connection}
      className="inline-flex items-center justify-center gap-[5px] leading-[1.55] text-soft [&_svg]:stroke-[1.8] data-[state=local]:[&_svg]:text-lan data-[state=remote]:[&_svg]:text-remote"
    >
      <Icon name={icons[connection]} size={15} />
      {connectionLabel(connection)}
    </span>
  )
}
