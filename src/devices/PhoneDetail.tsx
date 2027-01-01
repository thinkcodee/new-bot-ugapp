import type { MobileView } from '../../shared/mobile'
import { strings } from '../../shared/strings'
import { Icon } from '../ui/Icon'
import { sharedBots } from './GrantChoices'
import { PhoneDiagram, PhoneStatus } from './PhoneDiagram'
import { isAndroidPhone, type Phone, phoneStatus } from './phoneStatus'

interface Props {
  phone: Phone
  view: MobileView
  failure: string
  onPage: (page: 'local' | 'remote' | 'setup') => void
  onPause: () => void
  onResume: () => void
}

export function PhoneDetail({ phone, view, failure, onPage, onPause, onResume }: Props) {
  const words = strings().deviceManager
  const connection = phoneStatus(view.isOn, phone)
  const hint = failure || (connection === 'off' ? words.restart : connection === 'offline' ? words.reconnect : null)
  return (
    <div className="flex min-h-full flex-col justify-center px-8 pt-[34px] pb-[31px] max-[826px]:px-[22px] max-[730px]:px-3 max-[650px]:px-[15px] [@media(max-height:650px)]:py-4">
      <div className="mt-1 mb-[29px] text-center max-[650px]:mb-3 [@media(max-height:650px)]:mb-3">
        <PhoneDiagram connection={connection} isAndroid={isAndroidPhone(phone)} />
        <h2 className="mt-[17px] mb-[3px] text-xl leading-[1.35] font-semibold tracking-tight wrap-anywhere max-[650px]:mt-2 [@media(max-height:650px)]:mt-2">
          <bdi>{phone.phone}</bdi>
        </h2>
        <div className="text-sm leading-[1.6] [&_svg]:size-4">
          <PhoneStatus connection={connection} />
        </div>
      </div>
      {hint && (
        <p
          role={failure ? 'alert' : undefined}
          className="-mt-3.5 mb-4 text-center text-sm text-pretty wrap-anywhere text-soft [&[role=alert]]:text-danger max-[650px]:mt-0 [@media(max-height:650px)]:mt-0"
        >
          {hint}
        </p>
      )}
      <div className="space-y-[3px] rounded-xl border border-line bg-surface p-1 text-md [&>*]:flex [&>*]:min-h-[61px] [&>*]:items-center [&>*]:gap-3 [&>*]:px-[15px] [&>*]:py-2.5 max-[650px]:text-sm max-[826px]:[&>*]:gap-2.5 max-[826px]:[&>*]:px-2 [&>*+*]:relative [&>*+*]:before:absolute [&>*+*]:before:-top-0.5 [&>*+*]:before:right-[15px] [&>*+*]:before:left-[47px] [&>*+*]:before:h-px [&>*+*]:before:bg-line">
        <AccessRow grant={phone} bots={view.bots} onClick={() => onPage('local')} />
        <RemoteSetting
          phone={phone}
          isOn={view.isOn}
          hasBots={Boolean(sharedBots(view.bots, phone.botIds).length)}
          onSetup={() => onPage('setup')}
          onPause={onPause}
          onResume={onResume}
        />
        {phone.remote && <AccessRow grant={phone.remote} bots={view.bots} onClick={() => onPage('remote')} />}
      </div>
    </div>
  )
}

interface AccessProps {
  grant: Phone | NonNullable<Phone['remote']>
  bots: MobileView['bots']
  onClick: () => void
}

function AccessRow({ grant, bots, onClick }: AccessProps) {
  const {
    devices: { mobile },
    deviceManager,
  } = strings()
  const isRemote = 'isEnabled' in grant
  const permissions = grant.permissions ?? []
  const summary = mobile.grant(
    sharedBots(bots, grant.botIds).length,
    permissions.filter((item) => item !== 'execute').length,
  )
  return (
    <button type="button" onClick={onClick} className="w-full rounded-md text-left">
      <span className="shrink-0 text-soft">
        <Icon name={isRemote ? 'remote' : 'wifi'} size={20} />
      </span>
      <span className="flex flex-1 flex-wrap items-center justify-between gap-x-2">
        {isRemote ? mobile.remoteAccess : mobile.localAccess}
        <span className="text-sm text-soft">
          {summary}
          {permissions.includes('execute') && ' · ' + deviceManager.executes}
        </span>
      </span>
      <span className="shrink-0 text-muted">
        <Icon name="chevron" size={17} />
      </span>
    </button>
  )
}

function RemoteSetting({
  phone,
  isOn,
  hasBots,
  onSetup,
  onResume,
  onPause,
}: Omit<Props, 'view' | 'failure' | 'onPage'> & { isOn: boolean; hasBots: boolean; onSetup: () => void }) {
  const {
    devices: { mobile },
    deviceManager: words,
  } = strings()
  const remote = phone.remote
  const issue = isOn && remote?.isEnabled && !remote.isAvailable
  const state = !isOn
    ? mobile.remoteOff
    : !remote
      ? hasBots
        ? words.notSet
        : mobile.noBots
      : !remote.isEnabled
        ? mobile.remotePaused
        : issue
          ? words.disconnected
          : remote.isOnline
            ? words.inUse
            : mobile.remoteReady
  const action = !remote
    ? { text: words.setup, label: mobile.setupRemote, icon: null, run: onSetup }
    : !remote.isEnabled
      ? { text: words.resume, label: mobile.resumeRemote, icon: 'play' as const, run: onResume }
      : issue
        ? { text: words.retry, label: mobile.retryRemote, icon: 'refresh' as const, run: onResume }
        : { text: words.pause, label: mobile.pauseRemote, icon: 'pause' as const, run: onPause }
  return (
    <div>
      <span className="shrink-0 text-soft">
        <Icon name="tails" size={21} />
      </span>
      <div className="flex min-w-0 flex-1 flex-wrap items-baseline gap-x-2 max-[650px]:block">
        <h3>{mobile.tailscale}</h3>
        <span
          data-issue={issue || undefined}
          title={state === mobile.remoteReady ? mobile.remoteTest : undefined}
          className="text-xs text-muted data-issue:text-danger"
        >
          {state}
        </span>
      </div>
      {isOn && (
        <button
          type="button"
          aria-label={action.label}
          disabled={!remote && !hasBots}
          onClick={action.run}
          className="flex min-h-[30px] shrink-0 items-center gap-[5px] rounded-md bg-bubble px-3 text-sm"
        >
          {action.icon && <Icon name={action.icon} size={15} />}
          {action.text}
        </button>
      )}
    </div>
  )
}
