import { type RefObject, useEffect, useLayoutEffect, useRef, useState } from 'react'

const OVERSCAN_PX = 800

type Pages = ReadonlyMap<number, number>
type Range = { start: number; end: number; height: number }
interface Options {
  scroll: RefObject<HTMLElement | null>
  count: number
  keys?: readonly number[]
  tail: number
  estimate: number
  target: number
  isReady?: boolean
  initial?: Pages
  snapshot?: RefObject<Pages>
}

/** Zero means mounted. Adjacent placeholders share a single element, including pages already measured. */
export function usePageWindow({
  scroll,
  count,
  keys,
  tail,
  estimate,
  target,
  initial,
  snapshot,
  isReady = true,
}: Options) {
  const list = useRef<HTMLDivElement>(null)
  const [pages, setPages] = useState<Pages>(() => initial ?? new Map())
  const anchor = useRef<{ index: number; top: number } | null>(null)
  const canObserve = typeof IntersectionObserver !== 'undefined'
  let mounted: Map<number, number> | undefined
  const ranges: Range[] = []
  for (let index = 0; index < count; index++) {
    const key = keys?.[index] ?? index
    const isPinned = index >= count - tail || index === target
    if (isReady && canObserve && isPinned && pages.get(key) !== 0) {
      mounted ??= new Map(pages)
      mounted.set(key, 0)
    }
    const height = !canObserve || isPinned ? 0 : (pages.get(key) ?? estimate)
    const previous = ranges.at(-1)
    if (height && previous?.height) {
      previous.height += height
      previous.end++
    } else ranges.push({ start: index, end: index + 1, height })
  }
  if (mounted) setPages(mounted)

  useLayoutEffect(() => {
    if (snapshot) snapshot.current = pages
    // Keep the first visible page still as estimates above it give way to measured heights.
    const position = anchor.current
    anchor.current = null
    if (!position || !scroll.current) return
    const page = list.current?.querySelector(`:scope > [data-page="${position.index}"]`)
    if (!page) return
    const shift = page.getBoundingClientRect().top - position.top
    if (shift) scroll.current.scrollTop += shift
  }, [pages, scroll, snapshot])

  useEffect(() => {
    const viewport = scroll.current
    const container = list.current
    if (!viewport || !container || count <= tail || !isReady || !canObserve) return
    const observer = new IntersectionObserver(
      () => {
        if (!container.isConnected) return
        const { top, bottom } = viewport.getBoundingClientRect()
        let position = null
        let gap = null
        const next = new Map(pages)
        for (const child of container.children) {
          const rect = child.getBoundingClientRect()
          const start = Number(child.getAttribute('data-page'))
          if (rect.bottom < top - OVERSCAN_PX || rect.top > bottom + OVERSCAN_PX) {
            if (child.childElementCount && start < count - tail && start !== target && rect.height && !inUse(child))
              next.set(keys?.[start] ?? start, rect.height)
            continue
          }
          // A scrollbar drag can land anywhere in a gap. Only mount the part near the viewport.
          const end = Number(child.getAttribute('data-end'))
          let offset = rect.top
          for (let index = start; index < end && offset <= bottom + OVERSCAN_PX; index++) {
            const key = keys?.[index] ?? index
            const height = child.childElementCount ? rect.height : (pages.get(key) ?? estimate)
            if (offset + height >= top - OVERSCAN_PX) next.set(key, 0)
            if (offset + height > top && offset < bottom) {
              if (child.childElementCount) position ??= { index, top: offset }
              else gap ??= { index, top: offset }
            }
            offset += height
          }
        }
        if (next.size === pages.size && Array.from(next).every(([index, height]) => pages.get(index) === height)) return
        anchor.current = position ?? gap
        setPages(next)
      },
      { root: viewport, rootMargin: `${OVERSCAN_PX}px 0px` },
    )
    for (const child of container.children) observer.observe(child)
    return () => observer.disconnect()
  }, [scroll, count, keys, tail, target, pages, canObserve, estimate, isReady])

  return { list, ranges }
}

function inUse(page: Element) {
  const selection = window.getSelection()
  return (
    page.contains(document.activeElement) ||
    (selection && !selection.isCollapsed && selection.containsNode(page, true)) ||
    page.querySelector('[aria-expanded="true"], [data-open="true"], dialog[open], [data-picked-image]')
  )
}
