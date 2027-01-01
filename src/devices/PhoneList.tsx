import { AnimatePresence, motion, useIsPresent } from 'motion/react'
import { type ReactNode, useRef, useState } from 'react'
import type { MobileView } from '../../shared/mobile'
import { strings } from '../../shared/strings'
import { ContextMenu, type MenuEntry } from '../ui/ContextMenu'
import { Icon } from '../ui/Icon'
import { POP } from '../ui/motion'
import { Switch } from '../ui/Switch'
import { useLightDismiss } from '../ui/useLightDismiss'
import { sharedBots } from './GrantChoices'
import { DownloadEntry } from './MobileDownload'
import { PhoneImage, PhoneStatus } from './PhoneDiagram'
import { deviceStatus, isAndroidPhone, type Phone, phoneStatus } from './phoneStatus'

interface Props {
  view: MobileView
  selected: Phone
  onToggle: () => void
  onChoose: (id: string) => void
  onPage: (page: 'local' | 'remote' | 'download' | 'setup') => void
  onRevoke: () => void
  onPause: () => void
}
export function PhoneList({ view, selected, onToggle, onChoose, onPage, onRevoke, onPause }: Props) {
  const {
    deviceManager: words,
    devices: { mobile },
  } = strings()
  const { count } = deviceStatus(view)
  const items: MenuEntry[] = [{ label: mobile.localAccess, icon: 'wifi', onSelect: () => onPage('local') }]
  if (selected.remote) items.push({ label: mobile.remoteAccess, icon: 'remote', onSelect: () => onPage('remote') })
  else if (view.isOn)
    items.push({
      label: mobile.setupRemote,
      icon: 'remote',
      disabled: !sharedBots(view.bots, selected.botIds).length,
      onSelect: () => onPage('setup'),
    })
  if (view.isOn && selected.remote?.isEnabled && !selected.remote.isAvailable)
    items.push({ label: mobile.pauseRemote, icon: 'pause', onSelect: onPause })

  items.push('separator', { label: words.revoke, icon: 'unlink', danger: true, onSelect: onRevoke })
  return (
    <>
      <div className="relative flex min-h-10 shrink-0 items-center gap-2 px-3 text-md max-[650px]:mx-[3px] max-[650px]:mt-px max-[650px]:mb-[9px] max-[650px]:min-h-[38px] max-[650px]:text-sm">
        <span className="shrink-0 text-soft min-[650px]:max-[730px]:hidden [[data-font-size=extra-large]_&]:hidden">
          <Icon name="laptop" size={21} />
        </span>
        <div className="flex min-w-0 items-center gap-0.5 leading-tight">
          <label htmlFor="mobile-access">{words.enable}</label>
          <DeviceHelp label={words.info}>
            <p>{words.explanation}</p>
          </DeviceHelp>
        </div>
        <div className="ml-auto flex">
          <Switch id="mobile-access" isOn={view.isOn} onChange={onToggle} />
        </div>
      </div>
      <div className="mx-[11px] mt-[13px] mb-[7px] flex flex-wrap items-center justify-between gap-x-1 border-t border-ink/8 pt-[17px] text-xs text-soft max-[650px]:hidden">
        <span>{words.paired}</span>
        <span className="text-muted">{words.count(count, view.phones.length)}</span>
      </div>
      <div className="min-h-0 flex-1 overflow-auto overscroll-contain max-[650px]:flex max-[650px]:flex-none max-[650px]:gap-1">
        {view.phones.map((phone, index) => {
          const isSelected = phone.id === selected.id
          return (
            <div className="relative mb-1 max-[650px]:mb-0 max-[650px]:shrink-0" key={phone.id}>
              <button
                type="button"
                aria-current={isSelected}
                onClick={() => onChoose(phone.id)}
                ref={isSelected ? showSelected : undefined}
                className="flex min-h-[58px] w-full items-center gap-3 rounded-md px-2.5 py-[7px] text-left aria-current:bg-hover aria-current:pr-9 max-[650px]:gap-[7px] max-[650px]:min-h-[55px] max-[650px]:py-1.5 max-[650px]:px-[9px] max-[650px]:aria-current:pr-8"
              >
                <span
                  data-tint={index % 3}
                  className="w-[23px] shrink-0 drop-shadow-sm data-[tint=1]:hue-rotate-[65deg] data-[tint=2]:-hue-rotate-[76deg] max-[650px]:w-[18px]"
                >
                  <PhoneImage isAndroid={isAndroidPhone(phone)} />
                </span>
                <span className="flex min-w-0 flex-col items-start gap-px text-xs">
                  <bdi
                    className="max-w-full truncate text-md max-[650px]:text-sm leading-[1.45] font-medium"
                    title={phone.phone}
                  >
                    {phone.phone}
                  </bdi>
                  <PhoneStatus connection={phoneStatus(view.isOn, phone)} />
                </span>
              </button>
              {isSelected && <PhoneMenu label={words.more(phone.phone)} items={items} />}
            </div>
          )
        })}
      </div>
      <DownloadEntry onClick={() => onPage('download')} />
    </>
  )
}

function showSelected(element: HTMLButtonElement | null) {
  element?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' })
}

function PhoneMenu({ label, items }: { label: string; items: MenuEntry[] }) {
  const [anchor, setAnchor] = useState<DOMRect | null>(null)
  return (
    <>
      <button
        type="button"
        aria-label={label}
        aria-haspopup="menu"
        aria-expanded={Boolean(anchor)}
        data-menu=""
        onClick={(event) => setAnchor(anchor ? null : event.currentTarget.getBoundingClientRect())}
        className="absolute top-1/2 right-2.5 grid size-7 -translate-y-1/2 place-items-center rounded-full text-soft aria-expanded:bg-surface max-[650px]:right-[3px]"
      >
        <Icon name="more" />
      </button>
      <AnimatePresence>
        {anchor && (
          <ContextMenu
            label={label}
            x={anchor.right + 5}
            y={anchor.top - 6}
            items={items}
            onClose={() => setAnchor(null)}
          />
        )}
      </AnimatePresence>
    </>
  )
}

interface HelpProps {
  label: string
  children: ReactNode
  isGuide?: boolean
}

export function DeviceHelp({ label, children, isGuide }: HelpProps) {
  const ref = useRef<HTMLDivElement>(null)
  const [isOpen, setOpen] = useState(false)
  useLightDismiss(ref, isOpen, () => setOpen(false))
  return (
    <div ref={ref} className="flex shrink-0">
      <button
        type="button"
        aria-label={label}
        aria-expanded={isOpen}
        onClick={() => setOpen(!isOpen)}
        data-guide={isGuide || undefined}
        className="grid size-[22px] place-items-center rounded-full text-muted data-guide:flex data-guide:size-auto data-guide:items-center data-guide:gap-2 data-guide:rounded-md data-guide:px-[11px] data-guide:py-2 data-guide:text-sm data-guide:text-soft max-[650px]:data-guide:absolute max-[650px]:data-guide:top-2 max-[650px]:data-guide:left-14 max-[650px]:data-guide:[&:lang(en)]:left-28"
      >
        <Icon name={isGuide ? 'help' : 'info'} size={isGuide ? 17 : 15} />
        {isGuide && <span className="max-[650px]:hidden">{label}</span>}
      </button>
      <AnimatePresence>
        {isOpen && (
          <HelpCard isGuide={isGuide}>
            {isGuide && (
              <div className="mb-2 flex items-center justify-between text-md font-medium text-ink">
                {label}
                <button
                  type="button"
                  aria-label={strings().ui.close}
                  onClick={() => setOpen(false)}
                  className="grid size-8 place-items-center rounded-full text-soft"
                >
                  <Icon name="close" />
                </button>
              </div>
            )}
            {children}
          </HelpCard>
        )}
      </AnimatePresence>
    </div>
  )
}

function HelpCard({ children, isGuide }: { children: ReactNode; isGuide?: boolean }) {
  return (
    <motion.div
      role="status"
      {...POP}
      inert={!useIsPresent()}
      data-guide={isGuide || undefined}
      className="absolute top-full left-0 z-10 mt-1.5 w-full space-y-2 rounded-lg bg-surface px-3.5 py-3 text-sm leading-relaxed text-soft shadow-pop data-guide:top-auto data-guide:bottom-[61px] data-guide:left-[15px] data-guide:w-[282px] data-guide:max-w-[calc(100%-30px)] max-[650px]:data-guide:top-10 max-[650px]:data-guide:bottom-auto"
    >
      {children}
    </motion.div>
  )
}
