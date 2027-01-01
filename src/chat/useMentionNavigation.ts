import { useRef, useState } from 'react'
import type { Bot } from '../../shared/bot'
import type { Thread } from '../harnessState'

interface Jump {
  from: string
  to: string
  top: number
  anchor?: { seq: number; offset: number }
  pages: ReadonlyMap<number, number>
  firstSeq?: number
}

export function useMentionNavigation(
  botId: string,
  bots: Bot[],
  { hasHistory, beforeSeq }: Thread,
  openBot: (id: string) => void,
) {
  const scrollRef = useRef<HTMLDivElement>(null)
  const pages = useRef<ReadonlyMap<number, number>>(new Map())
  const [jumps, setJumps] = useState<Jump[]>([])
  const [returnTo, setReturnTo] = useState<Jump>()
  const back = jumps.at(-1)
  const isReturning = returnTo?.from === botId

  return {
    scrollRef,
    pages,
    returnSeq: isReturning ? (returnTo.anchor?.seq ?? returnTo.firstSeq) : undefined,
    initialPages: returnTo?.pages,
    backBot: back && bots.find((bot) => bot.id === back.from),
    onBotChange() {
      if (returnTo && !isReturning) setReturnTo(undefined)
      if (back && back.to !== botId) setJumps([])
    },
    jumpTo(to: string) {
      if (to !== botId) {
        const jump = {
          from: botId,
          to,
          top: scrollRef.current?.scrollTop ?? 0,
          anchor: visibleMessage(scrollRef.current),
          pages: pages.current,
          firstSeq: hasHistory ? (beforeSeq ?? 0) : undefined,
        }
        setJumps([...jumps, jump])
      }
      openBot(to)
    },
    goBack(startNextAt: (top: (viewport: HTMLElement) => number) => void) {
      if (!back) return
      setJumps(jumps.slice(0, -1))
      setReturnTo(back)
      const { anchor, top } = back
      startNextAt((viewport) => {
        if (!anchor) return top
        const row = viewport.querySelector(`[data-message-seq="${anchor.seq}"]`)
        if (!row) return top
        return (
          viewport.scrollTop + row.getBoundingClientRect().top - viewport.getBoundingClientRect().top - anchor.offset
        )
      })
      openBot(back.from)
    },
  }
}

function visibleMessage(viewport: HTMLElement | null) {
  if (!viewport) return
  const bounds = viewport.getBoundingClientRect()
  for (const row of viewport.querySelectorAll<HTMLElement>('[data-message-seq]')) {
    const rect = row.getBoundingClientRect()
    if (rect.bottom > bounds.top && rect.top < bounds.bottom)
      return { seq: Number(row.dataset.messageSeq), offset: rect.top - bounds.top }
  }
}
