import { AnimatePresence, motion, useIsPresent } from 'motion/react'
import { type ComponentProps, type ReactNode, useState } from 'react'
import type { Bot } from '../../shared/bot'
import type { MobileBridge, MobileView } from '../../shared/mobile'
import { strings } from '../../shared/strings'
import { ipcErrorMessage, type Loaded } from '../ipcErrorMessage'
import { Button, PrimaryButton } from '../ui/Button'
import { Dialog } from '../ui/Dialog'
import { Icon } from '../ui/Icon'
import { IconButton } from '../ui/IconButton'
import { EASE_SWIFT, POP } from '../ui/motion'
import { Switch } from '../ui/Switch'
import { useFlash } from '../ui/useFlash'
import { Approval } from './Approval'
import { DeviceConfirm } from './DeviceConfirm'
import { DevicePage } from './DevicePage'
import { Invitation, RemoteSetup } from './Invitation'
import { MobileDownload } from './MobileDownload'
import type { MobilePlatform } from './mobileDownloads'
import { PairingGuide } from './PairingGuide'
import { PhoneAccess } from './PhoneAccess'
import { PhoneDetail } from './PhoneDetail'
import { PhoneList } from './PhoneList'
import { deviceStatus, type Phone } from './phoneStatus'

interface Props {
  bridge: MobileBridge
  roster: Bot[]
  onClose: () => void
}
interface DialogProps extends Props {
  dialog: Loaded<MobileView> | { kind: 'loading' }
  onRetry: () => void
}

export function DeviceDialog({ dialog, onRetry, ...props }: DialogProps) {
  const words = strings().deviceManager
  if (dialog.kind === 'loaded') return <Manager {...props} view={dialog.value} />
  return (
    <Dialog labelledBy="devices-title" onClose={props.onClose} className="w-[360px] rounded-2xl bg-canvas">
      <div className="space-y-3 p-6 text-sm">
        <div className="flex items-center justify-between">
          <h2 id="devices-title" className="text-xl font-semibold">
            {words.title}
          </h2>
          <IconButton icon="close" label={words.close} onClick={props.onClose} />
        </div>
        {dialog.kind === 'failed' ? (
          <>
            <p role="alert" className="wrap-anywhere text-danger">
              {dialog.message}
            </p>
            <Button onClick={onRetry}>{words.retry}</Button>
          </>
        ) : (
          <p>{words.loading}</p>
        )}
      </div>
    </Dialog>
  )
}

type Page = 'detail' | 'local' | 'remote' | 'setup' | 'download' | 'pair' | 'remoteInvite'
type Confirmation = Omit<ComponentProps<typeof DeviceConfirm>, 'onClose'>

function Manager({ view, bridge, roster, onClose }: Props & { view: MobileView }) {
  const {
    devices: { mobile },
    deviceManager: words,
  } = strings()
  const [selected, setSelected] = useState<string | undefined>(view.tailscale?.phoneId ?? view.phones[0]?.id)
  const [page, setPage] = useState<Page>(
    view.tailscale ? 'remoteInvite' : view.invitation || view.pending ? 'pair' : 'detail',
  )
  const [platform, setPlatform] = useState<MobilePlatform>('ios')
  const [failure, setFailure] = useState('')
  const [busy, setBusy] = useState('')
  const [confirm, setConfirm] = useState<Confirmation | null>(null)
  const [notice, flash] = useFlash<string>()
  const current = selected === undefined ? view.phones.at(-1) : view.phones.find((phone) => phone.id === selected)
  const phone = current ?? view.phones[0]
  const active =
    page === 'download' || page === 'pair'
      ? page
      : !phone
        ? 'download'
        : !current || (page === 'remote' && !phone.remote)
          ? 'detail'
          : page
  const isGuide = active === 'download' || active === 'pair'
  const isRemote = active === 'remoteInvite'
  const isPairing = isRemote || active === 'pair'
  const isLive = Boolean(view.invitation || view.pending)
  const isPending = isPairing && Boolean(view.pending)
  const canBack = active !== 'detail' && (!isGuide || Boolean(phone))

  async function run(action: () => Promise<void>, label = words.working) {
    if (busy) return
    setFailure('')
    setBusy(label)
    try {
      await action()
    } catch (error) {
      setFailure(ipcErrorMessage(error))
    } finally {
      setBusy('')
    }
  }

  function leave(next: () => void) {
    if (busy) return
    setFailure('')
    if (isLive)
      void run(async () => {
        await bridge.cancel()
        next()
      })
    else next()
  }
  function navigate(next: Page, id = phone?.id) {
    leave(() => {
      setSelected(id)
      setPage(next)
    })
  }
  const home = () => navigate('detail')
  const close = () => leave(onClose)
  const download = () => navigate('download')

  function pair() {
    if (!view.isOn) return navigate('pair')
    generate(false)
  }
  function generate(isRemoteAccess: boolean) {
    void run(
      async () => {
        if (isRemoteAccess) {
          if (!phone) return
          await bridge.inviteRemote(phone.id)
          setPage('remoteInvite')
        } else {
          if (!view.isOn) await bridge.setEnabled(true)
          await bridge.invite()
          setPage('pair')
        }
      },
      isRemoteAccess ? mobile.checking : words.working,
    )
  }

  function answer(value: Parameters<MobileBridge['answer']>[1]) {
    const request = view.pending
    if (!request) return
    void run(async () => {
      await bridge.answer(request.id, value)
      if (value && !isRemote) setSelected(undefined)
      setPage('detail')
      flash(!value ? words.denied : isRemote ? words.remoteSuccess : words.success)
    })
  }

  function toggle() {
    if (!view.isOn) {
      void run(() => bridge.setEnabled(true))
      return
    }
    const disable = () =>
      void run(async () => {
        await bridge.setEnabled(false)
        setPage('detail')
      })
    if (!phone && !isLive) {
      disable()
      return
    }
    setConfirm({
      title: words.disable,
      body: words.disableBody(deviceStatus(view).count) + (isLive ? words.cancelOnDisable : ''),
      confirmLabel: words.turnOff,
      onConfirm: disable,
    })
  }

  function revoke(target: Phone) {
    setConfirm({
      title: words.revokeTitle(target.phone),
      body: target.remote ? mobile.revokeBoth(target.phone) : mobile.notice(target.phone),
      confirmLabel: mobile.revoke,
      onConfirm: () =>
        void run(async () => {
          await bridge.revoke(target.id)
          setPage('detail')
          flash(words.revoked(target.phone))
        }),
    })
  }
  function pause(target: Phone) {
    const remote = target.remote
    if (!remote) return
    setConfirm({
      title: words.pauseTitle(target.phone),
      body: mobile.pauseNotice(target.phone),
      confirmLabel: mobile.pauseRemote,
      isPositive: true,
      onConfirm: () => void run(() => bridge.setRemoteEnabled(remote.id, false)),
    })
  }
  function resume(target: Phone) {
    const remote = target.remote
    if (!remote) return
    void run(async () => {
      await bridge.setRemoteEnabled(remote.id, true)
      flash(remote.isEnabled ? words.retried : words.resumed)
    }, mobile.checking)
  }

  function content() {
    if (active === 'download')
      return <MobileDownload platform={platform} onPlatform={setPlatform} onPair={pair} disabled={Boolean(busy)} />
    if (isPairing) {
      const back = isRemote ? home : download
      if (view.pending)
        return (
          <Approval
            key={view.pending.id}
            request={view.pending}
            bots={view.bots}
            roster={roster}
            target={isRemote ? phone : undefined}
            onBack={isRemote ? home : undefined}
            isBusy={Boolean(busy)}
            onAnswer={answer}
          />
        )
      if (view.invitation || !view.isOn || (!failure && !isRemote))
        return <Invitation key={view.expiresAt} view={view} onBack={back} onGenerate={() => generate(isRemote)} />
      return (
        <DevicePage
          title={failure ? words.failed : view.isInterrupted ? words.interrupted : words.expired}
          onBack={isRemote ? home : undefined}
        >
          <p role="alert" className="text-sm text-soft">
            {failure} {words.retryHint}
          </p>
          <div className="mt-5 flex justify-end gap-2">
            <Button onClick={back}>{isRemote ? strings().ui.close : words.download}</Button>
            <PrimaryButton onClick={() => generate(isRemote)}>{words.again}</PrimaryButton>
          </div>
        </DevicePage>
      )
    }
    if (!phone) return null
    if (active === 'local' || active === 'remote')
      return (
        <PhoneAccess
          key={active === 'remote' ? phone.remote?.id : phone.id}
          phone={phone}
          route={active}
          bots={view.bots}
          roster={roster}
          bridge={bridge}
          isOn={view.isOn}
          onSetup={() => navigate('setup')}
          onBack={home}
          onCommit={(action, notice) =>
            void run(async () => {
              await action()
              if (notice) flash(notice)
            }, words.saving)
          }
        />
      )
    if (active === 'setup')
      return <RemoteSetup phone={phone} isOn={view.isOn} onBack={home} onGenerate={() => generate(true)} />
    return (
      <PhoneDetail
        view={view}
        failure={failure}
        phone={phone}
        onPage={navigate}
        onPause={() => pause(phone)}
        onResume={() => resume(phone)}
      />
    )
  }
  const step = active === 'download' ? 0 : isPending || (failure && !isLive && view.isOn) ? 2 : 1
  const showFailure = failure && active !== 'detail' && (!isPairing || isLive || !view.isOn)
  return (
    <Dialog
      labelledBy="devices-title"
      onClose={close}
      onCancel={canBack ? home : close}
      onKeyDown={(event) => {
        if (event.key !== 'Escape' || event.nativeEvent.isComposing) return
        if (event.currentTarget.querySelector('[aria-expanded="true"]')) event.preventDefault()
      }}
      className="h-[min(500px,calc(100dvh-36px))] w-[min(760px,calc(100vw-26px))] overflow-hidden rounded-2xl bg-canvas max-[650px]:h-[min(770px,calc(100dvh-12px))] max-[650px]:w-[min(490px,calc(100vw-26px))]"
    >
      <div
        className="relative grid h-full grid-cols-[236px_minmax(0,1fr)] grid-rows-[100%] max-[826px]:grid-cols-[226px_minmax(0,1fr)] max-[730px]:grid-cols-[206px_minmax(0,1fr)] max-[650px]:flex max-[650px]:flex-col"
        aria-busy={Boolean(busy)}
      >
        <aside
          inert={Boolean(busy)}
          className="flex min-h-0 shrink-0 flex-col border-r border-ink/8 bg-side px-3 pt-5 pb-3 max-[650px]:border-r-0 max-[650px]:border-b max-[650px]:py-2.5 [@media(max-height:650px)]:pt-3"
        >
          <div
            data-guide={isGuide || undefined}
            className="mr-[5px] mb-4 ml-[11px] flex min-h-[34px] shrink-0 items-center justify-between data-guide:mb-2 max-[650px]:mr-9 max-[650px]:mb-1.5 max-[650px]:ml-1"
          >
            <h2 id="devices-title" className="text-xl leading-[1.4] font-semibold tracking-tight">
              {words.title}
            </h2>
            {isGuide ? (
              phone ? (
                <button
                  type="button"
                  onClick={home}
                  className="flex items-center gap-1 rounded-md px-[7px] py-[5px] text-sm font-medium text-link"
                >
                  <span className="rotate-180">
                    <Icon name="chevron" size={17} />
                  </span>
                  {words.home}
                </button>
              ) : (
                view.isOn && <Switch isOn={view.isOn} label={words.enable} onChange={toggle} />
              )
            ) : (
              view.isOn && (
                <button
                  type="button"
                  onClick={pair}
                  className="flex items-center gap-1 rounded-md px-[7px] py-[5px] text-sm font-medium text-link"
                >
                  <Icon name="plus" size={16} />
                  {words.pair}
                </button>
              )
            )}
          </div>
          {isGuide ? (
            <PairingGuide platform={platform} step={step} onDownload={download} onPair={pair} />
          ) : (
            phone && (
              <PhoneList
                view={view}
                selected={phone}
                onToggle={toggle}
                onChoose={(id) => navigate('detail', id)}
                onPage={navigate}
                onRevoke={() => revoke(phone)}
                onPause={() => pause(phone)}
              />
            )
          )}
        </aside>
        <div className="flex min-h-0 min-w-0 flex-1 flex-col">
          <IconButton
            icon="close"
            iconSize={19}
            onClick={close}
            disabled={Boolean(busy)}
            label={words.close}
            className="absolute top-[11px] right-[11px] z-[2] max-[650px]:top-2 max-[650px]:right-2"
          />
          <motion.div
            key={active + (isPending ? 'approval' : '') + (isGuide ? '' : phone?.id)}
            initial={{ opacity: 0.35, x: active === 'detail' ? -9 : 9 }}
            animate={{ opacity: 1, x: 0 }}
            transition={{ duration: 0.165, ease: EASE_SWIFT }}
            inert={Boolean(busy)}
            className="min-h-0 flex-1 overflow-x-hidden overflow-y-auto overscroll-contain"
          >
            {content()}
          </motion.div>
          {showFailure && (
            <p role="alert" className="max-h-32 overflow-y-auto px-6 pb-4 text-sm wrap-anywhere text-danger">
              {failure}
            </p>
          )}
        </div>
        <AnimatePresence>{confirm && <DeviceConfirm {...confirm} onClose={() => setConfirm(null)} />}</AnimatePresence>
        <AnimatePresence>{(notice || busy) && <Notice>{busy || notice}</Notice>}</AnimatePresence>
      </div>
    </Dialog>
  )
}

function Notice({ children }: { children: ReactNode }) {
  return (
    <motion.div
      {...POP}
      role="status"
      inert={!useIsPresent()}
      className="pointer-events-none absolute bottom-4 left-1/2 z-20 w-max max-w-[92%] -translate-x-1/2 rounded-lg bg-ink px-3.5 py-2 text-sm text-canvas shadow-pop"
    >
      {children}
    </motion.div>
  )
}
