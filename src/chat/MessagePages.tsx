import { type ReactNode, type RefObject, useMemo } from 'react'
import { usePageWindow } from '../ui/usePageWindow'
import type { Message } from './chatMessages'

const PAGE_SIZE = 16
const TAIL_PAGES = 2
const ESTIMATED_ROW_PX = 88
const LONG_REPLY_CHARS = 420

interface Props {
  messages: Message[]
  scrollRef: RefObject<HTMLElement | null>
  snapshot?: RefObject<ReadonlyMap<number, number>>
  initialPages?: ReadonlyMap<number, number>
  target?: number
  isReady?: boolean
  children: (message: Message, index: number, atTail: boolean) => ReactNode
}

export function MessagePages({ messages, scrollRef, initialPages, snapshot, target, isReady, children }: Props) {
  const { starts, keys } = useMemo(() => messagePages(messages), [messages])
  const count = starts.length
  const focused = target === undefined ? -1 : messages.findIndex((message) => containsMessage(message, target))
  const { list, ranges } = usePageWindow({
    scroll: scrollRef,
    isReady,
    count,
    keys,
    tail: TAIL_PAGES,
    estimate: PAGE_SIZE * ESTIMATED_ROW_PX,
    initial: initialPages,
    snapshot,
    target: focused < 0 ? -1 : starts.findLastIndex((start) => start <= focused),
  })
  return (
    <div ref={list} data-pages="" className="flex flex-col">
      {ranges.map(({ start: page, end, height }) => {
        const start = starts[page]
        return (
          <div
            key={keys[page]}
            data-page={page}
            data-end={end}
            className="group/page flex flex-col gap-1.5 pb-1.5 last:pb-0"
            style={{ height: height || undefined }}
          >
            {!height &&
              messages
                .slice(start, starts[page + 1])
                .map((message, offset) => children(message, start + offset, page >= count - TAIL_PAGES))}
          </div>
        )
      })}
    </div>
  )
}

function messagePages(messages: Message[]) {
  const starts: number[] = []
  const keys: number[] = []
  let group: number | undefined
  let previousGroup: number | undefined
  let start = 0
  let sinceSeq = 0
  for (const [index, message] of messages.entries()) {
    const seq = 'seq' in message ? message.seq : undefined
    const next = seq === undefined ? undefined : Math.floor((seq - 1) / PAGE_SIZE)
    const long = message.kind === 'bot' && seq !== undefined && message.text.length >= LONG_REPLY_CHARS
    if (
      index > 0 &&
      (long || index - sinceSeq >= PAGE_SIZE || (next !== undefined && group !== undefined && group !== next))
    ) {
      start = index
      sinceSeq = index
      group = undefined
    }
    if (start === index) {
      starts.push(index)
      keys.push(-index - 1)
    }
    if (seq !== undefined) sinceSeq = index
    if (group === undefined && next !== undefined && seq !== undefined) {
      group = next
      keys[keys.length - 1] = long || previousGroup === next ? seq * 2 + 1 : next * 2
      previousGroup = next
    }
  }
  return { starts, keys }
}

function containsMessage(message: Message, seq: number): boolean {
  if (message.kind === 'unchanged') return message.items.some((item) => containsMessage(item, seq))
  return (message.kind === 'bot' || message.kind === 'user') && message.seq === seq
}
