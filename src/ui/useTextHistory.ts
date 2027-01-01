import { type KeyboardEvent, useEffectEvent, useLayoutEffect, useRef } from 'react'

interface Navigation {
  texts: string[]
  index: number
  draft: string
  canExtend: boolean
}

export function useTextHistory(
  history: string[],
  loadEarlier: (() => Promise<boolean>) | undefined,
  draft: string,
  replace: (editor: HTMLElement, text: string) => void,
) {
  const navigation = useRef<Navigation | null>(null)
  const pending = useRef<HTMLElement | null>(null)
  const reset = () => {
    navigation.current = null
    pending.current = null
  }
  const show = (editor: HTMLElement, isPrevious: boolean) => {
    const current = navigation.current
    let texts = current?.texts ?? history
    let index = (current?.index ?? texts.length) + (isPrevious ? -1 : 1)
    pending.current = null
    if (index < 0) {
      if (loadEarlier) {
        pending.current = editor
        void loadEarlier().then((loaded) => {
          if (!loaded) pending.current = null
        })
        return
      }
      if (!current?.canExtend) return
      const start = history.findLastIndex(
        (text, at) => text === texts[0] && texts.every((item, offset) => history[at + offset] === item),
      )
      if (start < 1) return
      index = start - 1
      texts = history.slice(0, start + texts.length)
    }
    const saved = current?.draft ?? draft
    const text = index >= texts.length ? saved : texts[index]
    replace(editor, text)
    navigation.current = index >= texts.length ? null : { texts, index, draft: saved, canExtend: Boolean(loadEarlier) }
    const fromStart = isPrevious && !isOneLine(editor, text)
    document.getSelection()?.collapse(editor, fromStart ? 0 : editor.childNodes.length)
  }
  const showPending = useEffectEvent(() => {
    const editor = pending.current
    pending.current = null
    if (editor && editor === document.activeElement) show(editor, true)
  })
  const complete = !loadEarlier
  useLayoutEffect(() => {
    if (complete) showPending()
  }, [complete])
  const recall = (event: KeyboardEvent<HTMLDivElement>): boolean => {
    if (
      (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') ||
      event.nativeEvent.isComposing ||
      event.shiftKey ||
      event.ctrlKey ||
      event.metaKey ||
      event.altKey
    )
      return false
    const isPrevious = event.key === 'ArrowUp'
    if (!navigation.current && (!isPrevious || (!history.length && !loadEarlier) || draft.trim() !== '')) return false
    if (!atHistoryBoundary(event.currentTarget, draft, isPrevious, navigation.current !== null)) return false
    event.preventDefault()
    if (!pending.current || !isPrevious) show(event.currentTarget, isPrevious)
    return true
  }
  return { recall, reset }
}

function atHistoryBoundary(editor: HTMLElement, text: string, isPrevious: boolean, isBrowsing: boolean): boolean {
  const selection = document.getSelection()
  if (!selection?.isCollapsed || !selection.anchorNode || !editor.contains(selection.anchorNode)) return false
  if (isBrowsing && isOneLine(editor, text)) return true
  const edge = selection.getRangeAt(0).cloneRange()
  if (isPrevious) edge.setStart(editor, 0)
  else edge.setEnd(editor, editor.childNodes.length)
  return edge.toString() === ''
}

/** Whether the box shows its text on one line: there Up and Down have no line to move the caret to. */
function isOneLine(editor: HTMLElement, text: string): boolean {
  const style = window.getComputedStyle(editor)
  const lineHeight =
    Number.parseFloat(style.lineHeight) + Number.parseFloat(style.paddingTop) + Number.parseFloat(style.paddingBottom)
  const oneLineHeight = Math.max(lineHeight, Number.parseFloat(style.minHeight) || 0)
  return !text.includes('\n') && editor.scrollHeight <= Math.ceil(oneLineHeight)
}
