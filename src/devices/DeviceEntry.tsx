import { AnimatePresence, motion, MotionConfig } from 'motion/react'
import { memo, useState } from 'react'
import type { Bot } from '../../shared/bot'
import type { MobileBridge, MobileView } from '../../shared/mobile'
import { strings } from '../../shared/strings'
import { type Loaded, settle } from '../ipcErrorMessage'
import { RailButton } from '../ui/RailButton'
import { useSubscription } from '../ui/useSubscription'
import { EASE_SWIFT } from '../ui/motion'
import { DeviceDialog } from './DeviceDialog'
import { deviceStatus, distinguishPhones } from './phoneStatus'

interface Props {
  bridge: MobileBridge
  roster: Bot[]
}

interface State {
  status: ReturnType<typeof deviceStatus>
  dialog: Loaded<MobileView> | { kind: 'loading' } | null
}

export const DeviceEntry = memo(function DeviceEntry({ bridge, roster }: Props) {
  const [{ status, dialog }, setState] = useState<State>(() => ({ status: deviceStatus(), dialog: null }))
  useSubscription(bridge.subscribe, (update) => {
    const view = distinguishPhones(update)
    const status = deviceStatus(view)
    setState((current) => ({ status, dialog: current.dialog && { kind: 'loaded', value: view } }))
  })
  async function open() {
    const loading = { kind: 'loading' } as const
    setState((current) => ({ ...current, dialog: loading }))
    const result = await settle(bridge.read().then(distinguishPhones))
    setState((current) =>
      current.dialog !== loading
        ? current
        : {
            status: result.kind === 'loaded' ? deviceStatus(result.value) : current.status,
            dialog: result,
          },
    )
  }
  return (
    <MotionConfig reducedMotion="user">
      <RailButton
        icon="devices"
        popup="dialog"
        label={strings().deviceManager.entry(status.label)}
        isExpanded={Boolean(dialog)}
        onClick={open}
      >
        {status.mark === 'live' && (
          <motion.span
            aria-hidden
            initial={{ opacity: 0, scale: 0.45 }}
            animate={{ opacity: 1, scale: 1 }}
            transition={{ duration: 0.17, ease: EASE_SWIFT }}
            className="absolute top-2.5 right-[9px] size-2 rounded-full bg-online ring-2 ring-side group-hover/tip:ring-hover group-has-aria-expanded/tip:ring-hover"
          />
        )}
        {status.mark === 'issue' && (
          <span
            aria-hidden
            className="absolute top-1.5 right-1.5 grid size-3.5 place-items-center rounded-full bg-warning text-xs leading-none font-bold text-black ring-2 ring-side group-hover/tip:ring-hover group-has-aria-expanded/tip:ring-hover"
          >
            !
          </span>
        )}
      </RailButton>
      <AnimatePresence>
        {dialog && (
          <DeviceDialog
            bridge={bridge}
            roster={roster}
            dialog={dialog}
            onRetry={open}
            onClose={() => setState((current) => ({ ...current, dialog: null }))}
          />
        )}
      </AnimatePresence>
    </MotionConfig>
  )
})
