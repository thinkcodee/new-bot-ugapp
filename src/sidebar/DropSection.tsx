import { type ReactNode, useState } from 'react'
import type { Bot } from '../../shared/bot'
import { Collapsible } from '../ui/Collapsible'
import { BOT_DRAG_TYPE, BotRow } from './BotRow'
import { useSidebar } from './SidebarContext'
import { moveBot, moveToSection } from './sidebarState'

interface Props {
  label: string
  sectionId: string | null
  bots: Bot[]
  collapsed: boolean
  isDragging?: boolean
  insert?: 'before' | 'after'
  children: ReactNode
}

export function DropSection({ label, sectionId, bots, collapsed, isDragging, insert, children }: Props) {
  const { update } = useSidebar()
  const [draggingId, setDraggingId] = useState<string>()
  const [targetId, setTargetId] = useState<string>()
  const [isOver, setIsOver] = useState(false)
  const clearTarget = () => {
    setTargetId(undefined)
    setIsOver(false)
  }
  const from = draggingId ? bots.findIndex((bot) => bot.id === draggingId) : -1
  const to = targetId ? bots.findIndex((bot) => bot.id === targetId) : -1
  const side = from < to ? 'after' : 'before'
  // Moving to another section can unmount the drag source before dragend bubbles.
  if (draggingId && from < 0) {
    setDraggingId(undefined)
    clearTarget()
  }

  return (
    <section
      aria-label={label}
      data-over={isOver || undefined}
      data-reorder-id={sectionId}
      data-dragging={isDragging || undefined}
      onDragOver={(event) => {
        if (!event.dataTransfer.types.includes(BOT_DRAG_TYPE)) return
        event.preventDefault()
        if (draggingId) setTargetId(botAt(event.target))
        else setIsOver(true)
      }}
      onDragLeave={(event) => {
        if (!(event.relatedTarget instanceof Node && event.currentTarget.contains(event.relatedTarget))) clearTarget()
      }}
      onDragEnd={() => {
        clearTarget()
        setDraggingId(undefined)
      }}
      onDrop={(event) => {
        clearTarget()
        const botId = event.dataTransfer.getData(BOT_DRAG_TYPE)
        if (!botId) return
        event.preventDefault()
        const target = botAt(event.target)
        if (botId === draggingId && target) update((state) => moveBot(state, botId, target))
        else if (!bots.some((bot) => bot.id === botId)) update((state) => moveToSection(state, botId, sectionId))
      }}
      className="group/section relative rounded-lg transition-colors duration-150 data-over:bg-hover data-dragging:[&>div]:opacity-40!"
    >
      {insert && (
        <span
          data-side={insert}
          className="pointer-events-none absolute inset-x-0 h-0.5 rounded-full bg-accent before:absolute before:-top-0.5 before:size-1.5 before:rounded-full before:bg-accent data-[side=before]:-top-1 data-[side=after]:-bottom-1"
        />
      )}
      {children}
      <Collapsible isOpen={!collapsed}>
        {bots.map((bot, index) => (
          <BotRow
            key={bot.id}
            bot={bot}
            onReorderStart={bots.length > 1 ? setDraggingId : undefined}
            isDragging={index === from}
            insert={index === to && from !== to ? side : undefined}
          />
        ))}
      </Collapsible>
    </section>
  )
}

function botAt(target: EventTarget) {
  return target instanceof Element ? target.closest<HTMLElement>('[data-bot]')?.dataset.bot : undefined
}
