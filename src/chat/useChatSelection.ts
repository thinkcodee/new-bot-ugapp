import { useMemo, useState } from 'react'
import type { Message } from './chatMessages'
import { type Selection, type SelectionEvent, selectableMessages, selectionOf } from './selection'

export function useChatSelection(messages: Message[], ready: boolean, loadAll?: () => Promise<boolean>) {
  const [selection, setSelection] = useState<Selection | null>(null)
  const [request, setRequest] = useState<Selection | null>(null)
  const active = selection !== null
  const selectable = useMemo(() => (active ? selectableMessages(messages) : []), [active, messages])
  const picked = useMemo(
    () => (selection ? selectable.filter((message) => selection.seqs.has(message.seq)) : []),
    [selection, selectable],
  )
  const dispatchSelection = (event: SelectionEvent) => {
    setRequest(null)
    setSelection((current) => selectionOf(current, event, selectable))
  }
  if (request && ready && !loadAll) {
    setRequest(null)
    setSelection({ ...request, seqs: new Set(selectable.map((message) => message.seq)) })
  }
  const selectAll = () => {
    if (!loadAll || !selection) return dispatchSelection({ kind: 'all' })
    setRequest(selection)
    void loadAll().then((loaded) => {
      if (!loaded) setRequest((current) => (current === selection ? null : current))
    })
  }
  return {
    selection,
    picked,
    isAll: ready && !loadAll && picked.length === selectable.length,
    isReading: request !== null,
    dispatchSelection,
    selectAll: ready && !request ? selectAll : undefined,
  }
}
