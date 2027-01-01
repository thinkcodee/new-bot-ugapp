import { memo, type ReactNode } from 'react'
import type { Bot } from '../../shared/bot'
import type { MobileView } from '../../shared/mobile'
import type { Permissions } from '../../shared/mobileSession'
import { strings } from '../../shared/strings'
import { BotAvatar } from '../bot/BotAvatar'
import { Segmented } from '../ui/Segmented'
import './grantChoices.css'

export type GrantTab = 'bots' | 'permissions'

interface TabsProps {
  first: GrantTab
  tab: GrantTab
  botCount: number
  permissionCount: number
  onChange: (tab: GrantTab) => void
}

export function GrantChoices({ first, tab, botCount, permissionCount, onChange }: TabsProps) {
  const words = strings().devices.mobile
  const bots = {
    id: 'bots',
    label: (first === 'bots' ? words.chooseBots : words.sharedBots) + ' · ' + botCount,
  } as const
  const permissions = { id: 'permissions', label: words.permissions + ' · ' + permissionCount } as const
  return (
    <div className="my-3 shrink-0 [&>div]:flex [&>div]:gap-[3px] [&>div]:bg-line [&>div]:p-[3px] [&_button]:h-auto [&_button]:min-h-[29px] [&_button]:flex-1 [&_button]:justify-center [&_button]:px-1 [&_button]:py-1 [&_button]:leading-[1.55] [&_button]:aria-pressed:font-semibold">
      <Segmented
        label={words.grantScope}
        options={first === 'bots' ? [bots, permissions] : [permissions, bots]}
        value={tab}
        onChange={onChange}
      />
    </div>
  )
}

interface BotListProps {
  bots: MobileView['bots']
  roster: Bot[]
  checked: ReadonlySet<string>
  onToggle?: (id: string) => void
  isDisabled?: boolean
}

export const GrantBots = memo(function GrantBots({ bots, roster, checked, onToggle, isDisabled }: BotListProps) {
  const byId = new Map(roster.map((bot) => [bot.id, bot]))
  return (
    <ChoiceList isGrid>
      {bots.length ? (
        bots.map(({ id, name }) => (
          <li key={id}>
            <Choice isChecked={checked.has(id)} isDisabled={isDisabled} onToggle={onToggle && (() => onToggle(id))}>
              <Avatar bot={byId.get(id)} />
              <bdi className="truncate" title={name}>
                {name}
              </bdi>
            </Choice>
          </li>
        ))
      ) : (
        <li className="col-span-full p-2.5 text-soft">{strings().devices.mobile.noBots}</li>
      )}
    </ChoiceList>
  )
})

const Avatar = memo(function Avatar({ bot }: { bot?: Bot }) {
  return bot ? <BotAvatar bot={bot} size={23} animated={false} /> : null
})

type Ordinary = Exclude<Permissions[number], 'execute'>
const PRIORITY: Record<Ordinary, number> = {
  read: 0,
  send: 1,
  history: 2,
  decide: 3,
  stopReply: 4,
  stopTask: 5,
  handoff: 6,
  core: 7,
  materials: 8,
  amend: 9,
  routines: 10,
  reports: 11,
  web: 12,
  team: 13,
}

interface PermissionsProps {
  choices: Ordinary[]
  enabled: Permissions
  checked: Permissions
  onToggle: (choice: Ordinary) => void
}

export function GrantPermissions({ choices, enabled, checked, onToggle }: PermissionsProps) {
  const words = strings().devices.mobile
  return (
    <ChoiceList>
      {choices.length ? (
        choices
          .toSorted((left, right) => PRIORITY[left] - PRIORITY[right])
          .map((choice) => (
            <li key={choice}>
              <Choice
                isChecked={checked.includes(choice)}
                isDisabled={!enabled.includes(choice) || (choice !== 'read' && !checked.includes('read'))}
                onToggle={() => onToggle(choice)}
              >
                {choice === 'send' && checked.includes('execute') ? words.sendWithExecution : words[choice]}
              </Choice>
            </li>
          ))
      ) : (
        <li className="p-2.5 text-soft">{words.namesOnly}</li>
      )}
    </ChoiceList>
  )
}

function ChoiceList({ children, isGrid }: { children: ReactNode; isGrid?: boolean }) {
  return (
    <ul
      data-device-choices=""
      data-grid={isGrid || undefined}
      className="min-h-[120px] flex-1 content-start gap-0.5 overflow-auto overscroll-contain rounded-xl border border-line bg-surface p-1.5 text-sm data-grid:grid data-grid:grid-cols-2 max-[740px]:data-grid:grid-cols-1"
    >
      {children}
    </ul>
  )
}

interface ChoiceProps {
  children: ReactNode
  isChecked: boolean
  isDisabled?: boolean
  onToggle?: () => void
}

function Choice({ children, isChecked, isDisabled, onToggle }: ChoiceProps) {
  if (!onToggle) return <span className="flex min-h-[37px] items-center gap-2.5 px-2.5 py-[7px]">{children}</span>
  return (
    <label className="flex min-h-[37px] items-center gap-2.5 rounded-md px-2.5 py-[7px] has-disabled:text-muted">
      <input
        type="checkbox"
        className="size-[15px] shrink-0 accent-accent focus-visible:ring-2 focus-visible:ring-accent disabled:opacity-50"
        checked={isChecked}
        disabled={isDisabled}
        onChange={onToggle}
      />
      {children}
    </label>
  )
}

export function sharedBots(bots: MobileView['bots'], ids: string[]) {
  const allowed = new Set(ids)
  return bots.filter((bot) => allowed.has(bot.id))
}
