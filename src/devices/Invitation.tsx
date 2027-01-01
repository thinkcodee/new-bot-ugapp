import { useState } from 'react'
import { type MobileView } from '../../shared/mobile'
import { strings } from '../../shared/strings'
import { Button, PrimaryButton } from '../ui/Button'
import { Icon } from '../ui/Icon'
import { QrCode } from '../ui/QrCode'
import { COPIED_LABEL, useCopy } from '../ui/useCopy'
import { useNow } from '../ui/useNow'
import { DevicePage } from './DevicePage'
import { PhoneDiagram } from './PhoneDiagram'
import { isAndroidPhone, type Phone, phoneStatus } from './phoneStatus'

interface Props {
  view: MobileView
  onBack: () => void
  onGenerate: () => void
}

export function Invitation({ view, onBack, onGenerate }: Props) {
  const {
    devices: { mobile },
    deviceManager: words,
  } = strings()
  const [isManual, setManual] = useState(false)
  const { invitation, expiresAt, tailscale } = view
  if (!view.isOn)
    return (
      <div className="flex min-h-full flex-col items-center justify-center gap-4 px-6 text-center">
        <PhoneDiagram connection="pair" />
        <h2 className="text-xl font-semibold">{words.start}</h2>
        <p className="text-md text-soft">{words.startHint}</p>
        <PrimaryButton onClick={onGenerate}>{words.startPair}</PrimaryButton>
      </div>
    )
  const actions = invitation && (
    <div className="mt-1 flex flex-wrap items-center justify-center gap-2">
      <button
        type="button"
        onClick={() => setManual(!isManual)}
        className="inline-flex min-h-[30px] items-center gap-1.5 rounded-md px-2 text-sm font-medium text-link"
      >
        <Icon name={isManual ? 'qr' : 'key'} size={16} />
        {isManual ? words.showCode : words.manualInvite}
      </button>
      <CopyInvitation invitation={invitation} />
    </div>
  )
  if (tailscale && invitation)
    return (
      <DevicePage title={words.remoteInvite} onBack={onBack}>
        <div className="mx-auto mt-0.5 mb-2.5 max-w-full text-center">
          {isManual ? (
            <ManualCode text={invitation} />
          ) : (
            <div className="mx-auto grid size-36 place-items-center rounded-xl bg-white shadow-ring">
              <QrCode text={invitation} label={mobile.qr} size={125} />
            </div>
          )}
          {expiresAt && <Countdown expiresAt={expiresAt} />}
        </div>
        <p className="text-sm leading-normal text-soft">{mobile.remoteScan}</p>
        <details open className="mt-3 rounded-lg bg-bubble px-3.5 py-2.5 text-sm text-soft">
          <summary>{words.verify}</summary>
          <code className="mt-1.5 block text-xs select-text">{tailscale.host}</code>
          <code className="mt-1.5 block text-xs break-all select-text">{tailscale.pin}</code>
        </details>
        <div className="mt-2.5 flex flex-wrap items-center justify-between gap-1">
          {actions}
          <Button onClick={onBack}>{mobile.cancel}</Button>
        </div>
      </DevicePage>
    )
  return (
    <div className="flex min-h-full flex-col items-center justify-center px-6 pt-8 pb-7 text-center">
      <h2 className="text-xl leading-[1.4] font-semibold tracking-tight">{isManual ? words.manual : words.scan}</h2>
      <p className="mt-2 text-sm leading-[1.7] text-soft">
        {words.sameNetwork}
        <br />
        {words.path(isManual ? words.manualMethod : words.scanMethod)}
      </p>
      <div className="mt-[18px] w-full">
        {!invitation ? (
          <div
            role="alert"
            className="relative mx-auto grid size-[184px] place-items-center rounded-xl bg-surface text-md font-semibold ring-2 ring-accent/35"
          >
            <span className="absolute text-muted/15 blur-[5px]">
              <Icon name="tiles" size={157} />
            </span>
            {view.isInterrupted ? words.interrupted : words.expired}
          </div>
        ) : isManual ? (
          <ManualCode text={invitation} />
        ) : (
          <div className="mx-auto grid size-[184px] place-items-center rounded-xl bg-white ring-2 ring-accent/35">
            <QrCode text={invitation} label={mobile.qr} size={176} />
          </div>
        )}
        {expiresAt && <Countdown expiresAt={expiresAt} />}
        {!invitation && <p className="mt-2 text-sm text-soft">{words.renew}</p>}
      </div>
      {invitation && <LocalIdentity invitation={invitation} />}
      {actions}
      <div className="mt-3.5 flex items-center justify-center gap-2.5 [&_button]:min-h-[37px]">
        <Button onClick={onBack}>{words.download}</Button>
        {!invitation && <PrimaryButton onClick={onGenerate}>{words.again}</PrimaryButton>}
      </div>
    </div>
  )
}

function LocalIdentity({ invitation }: { invitation: string }) {
  const [, address, pin] = invitation.split(' ')
  return (
    <details className="mt-[5px] max-w-full text-xs text-soft">
      <summary>{strings().deviceManager.private}</summary>
      <code className="mt-1 block select-text">{address}</code>
      <code className="mt-1 block break-all select-text">{pin}</code>
    </details>
  )
}

function ManualCode({ text }: { text: string }) {
  const words = strings().deviceManager
  return (
    <div className="mx-auto flex min-h-[184px] max-w-[405px] flex-col items-center justify-center gap-2 rounded-xl border border-line bg-surface px-5 py-3">
      <strong className="text-md">{words.manualInvite}</strong>
      <span className="text-xs text-soft">{words.manualHint}</span>
      <code className="text-sm leading-relaxed break-all select-text">{text}</code>
    </div>
  )
}

function CopyInvitation({ invitation }: { invitation: string }) {
  const [copied, copy] = useCopy()
  return (
    <button
      type="button"
      className="inline-flex min-h-[30px] items-center gap-1.5 rounded-md px-2 text-sm font-medium text-link"
      onClick={() => copy(invitation)}
    >
      <Icon name="copy" size={16} />
      {copied ? COPIED_LABEL[copied] : strings().devices.mobile.copy}
    </button>
  )
}

function Countdown({ expiresAt }: { expiresAt: number }) {
  const seconds = Math.max(0, Math.ceil((expiresAt - useNow(1000)) / 1000))
  const time = Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0')
  return (
    <div className="mt-[11px] flex items-center justify-center gap-2 text-sm text-soft tabular-nums">
      <Icon name="clock" size={15} />
      {strings().deviceManager.countdown(time)}
    </div>
  )
}

export function RemoteSetup({
  phone,
  isOn,
  onBack,
  onGenerate,
}: {
  phone: Phone
  isOn: boolean
  onBack: () => void
  onGenerate: () => void
}) {
  const {
    deviceManager: words,
    devices: { mobile },
    ui,
  } = strings()
  return (
    <DevicePage title={words.setupTitle} onBack={onBack}>
      <div className="mt-1.5 mb-5">
        <PhoneDiagram connection={phoneStatus(isOn, phone)} isAndroid={isAndroidPhone(phone)} />
      </div>
      <div className="space-y-2.5 text-sm leading-[1.55] text-soft">
        <p>
          <bdi>{phone.phone}</bdi> · {mobile.remoteSetup}{' '}
          <a
            className="inline-flex items-center gap-1 text-link hover:underline"
            href="https://tailscale.com/download"
            target="_blank"
            rel="noreferrer"
          >
            {mobile.downloadTailscale}
            <Icon name="arrowUpRight" size={14} />
          </a>
        </p>
        <p>{mobile.remoteLimit}</p>
        <p>{mobile.remotePrivacy}</p>
        {phone.remote && <p>{mobile.remoteReplace}</p>}
      </div>
      <div className="mt-5 flex justify-end gap-2">
        <Button onClick={onBack}>{ui.cancel}</Button>
        <PrimaryButton disabled={!isOn} onClick={onGenerate}>
          {mobile.generateRemote}
        </PrimaryButton>
      </div>
    </DevicePage>
  )
}
