import { motion } from 'motion/react'
import type { ReactElement } from 'react'
import type { OutfitId } from '../../shared/outfit'
import type { MiniApp } from '../../shared/miniApp'
import type { Run } from '../miniApp/miniAppRuns'
import type { TaskRef } from '../NavigationContext'
import { PANEL_TABS, type PanelTab } from '../panelTab'
import { TaskLive } from '../task/TaskLive'
import { useTasks } from '../TasksContext'
import type { IconName } from '../ui/Icon'
import { Segmented } from '../ui/Segmented'
import { BotBadge } from './BotBadge'
import { type Ability, AbilitiesTab } from './AbilitiesTab'
import { AbilitiesContext, type AbilitiesContextValue } from './AbilitiesContext'
import { FeedTab } from './FeedTab'
import { LibraryTab } from './LibraryTab'
import type { Look } from './LookPicker'
import { strings } from '../../shared/strings'

interface Props extends AbilitiesContextValue {
  customTab: ReactElement
  tab: PanelTab
  task: TaskRef | null // shown live in place of the panel, while it is one of this bot's
  ability: Ability // what the Bot 核心 tab shows
  onTab: (tab: PanelTab) => void
  onAbility: (ability: Ability) => void
  miniAppRuns: Run[] // of its mini apps that have been opened: how each is doing
  onDeleteMiniApp: (app: MiniApp) => Promise<void>
  thumbUrl: (app: MiniApp) => string
  onToggleRoutine: (routineId: string, isEnabled: boolean) => void
  onOpenLibraryItem: (path: string) => void
  onRename: (name: string) => void
  onPickLook: (look: Look) => void
  onPickAvatar: (avatar: string | undefined) => void
  onPickOutfit: (outfit: OutfitId[]) => void
}

const TAB_ICONS: Record<PanelTab, IconName> = {
  feed: 'pulse',
  abilities: 'skill',
  custom: 'sliders',
  library: 'folder',
}
const TABS = PANEL_TABS.map((id) => ({ id, label: strings().bot.panel.tabs[id], icon: TAB_ICONS[id] }))

export function BotPanel({
  bot,
  bots,
  thread,
  customTab,
  tab,
  task,
  ability,
  isOkrOn,
  accent,
  onPlanDuty,
  onAnswerDuty,
  onTab,
  onAbility,
  onFill,
  miniAppRuns,
  onDeleteMiniApp,
  thumbUrl,
  onToggleRoutine,
  onOpenLibraryItem,
  onRename,
  onPickLook,
  onPickAvatar,
  onPickOutfit,
}: Props) {
  const { entries, panel } = thread
  const content = () => {
    switch (tab) {
      case 'feed':
        return <FeedTab bot={bot} panel={panel} bots={bots} onToggleRoutine={onToggleRoutine} />
      case 'abilities':
        return (
          <AbilitiesContext value={{ bot, bots, thread, isOkrOn, accent, onFill, onPlanDuty, onAnswerDuty }}>
            <AbilitiesTab ability={ability} onAbility={onAbility} />
          </AbilitiesContext>
        )
      case 'custom':
        return customTab
      case 'library':
        return (
          <LibraryTab
            panel={panel}
            runs={miniAppRuns}
            onDeleteMiniApp={onDeleteMiniApp}
            onOpen={onOpenLibraryItem}
            thumbUrl={thumbUrl}
            onFill={onFill}
          />
        )
      default:
        return tab satisfies never
    }
  }

  const { taskOf } = useTasks()
  const live = task?.botId === bot.id ? taskOf(bot.id, task.taskId) : undefined
  if (live)
    return (
      <aside aria-label={strings().bot.panel.details} className="h-full bg-canvas">
        <TaskLive
          key={live.id}
          bot={bot}
          task={live}
          tasks={panel.tasks}
          flow={panel.flows.find((flow) => flow.id === live.flowId)}
          onFill={onFill}
        />
      </aside>
    )

  return (
    <aside
      aria-label={strings().bot.panel.details}
      className="@container relative h-full overflow-x-hidden overflow-y-auto bg-canvas"
    >
      <header className="relative z-20 px-[18px] pb-7">
        <BotBadge
          bot={bot}
          entries={entries}
          historyStats={thread.historyStats}
          panel={panel}
          onRename={onRename}
          onPickLook={onPickLook}
          onPickAvatar={onPickAvatar}
          onPickOutfit={onPickOutfit}
          onOpenTab={onTab}
        />
      </header>
      <nav className="sticky top-0 z-10 flex justify-center bg-canvas py-1 @max-[25em]:[&_button]:px-2 @max-[22em]:[&_svg]:hidden">
        <Segmented label={strings().bot.panel.content} options={TABS} value={tab} onChange={onTab} />
      </nav>
      <motion.div
        key={tab}
        initial={{ opacity: 0, y: 4 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.15 }}
        className="px-[18px] pb-6"
      >
        {content()}
      </motion.div>
    </aside>
  )
}
