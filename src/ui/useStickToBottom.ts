import { type RefObject, useCallback, useEffect, useLayoutEffect, useRef } from 'react'

const NEAR_BOTTOM_PX = 40

type StartPosition = number | ((viewport: HTMLElement) => number)

interface StickToBottom {
  stick: () => void // back to the bottom and following, for when the user sends
  release: () => void // stop following the bottom, for jumping to an earlier message
  startNextAt: (top: StartPosition) => void // the next chat opens scrolled to `top` instead of the bottom, for going back
}

/**
 * Keeps `ref` scrolled to the bottom while it or what it holds changes size, unless the user has scrolled up to read.
 * It watches the children `ref` has when it starts, so give it one that stays and put what comes and goes inside.
 * A new `key` (another chat) starts at the bottom again, or where `startNextAt` asked once.
 */
export function useStickToBottom(
  ref: RefObject<HTMLElement | null>,
  key: string,
  ready = true,
  before?: number,
): StickToBottom {
  const isStuck = useRef(true)
  const lastTop = useRef(0)
  const nextStartTop = useRef<StartPosition | null>(null)
  const currentKey = useRef<string | null>(null)
  const waitingTop = useRef<StartPosition | null>(null)
  const first = useRef(before)
  const previewBottom = useRef<number | null>(null)

  const stick = () => {
    waitingTop.current = null
    previewBottom.current = null
    const element = ref.current
    isStuck.current = true
    if (element) lastTop.current = scrollToBottom(element)
  }

  useEffect(() => {
    const element = ref.current
    if (!element) return
    // scroll events arrive a frame late, when content may have grown past our own scroll: only scrolling up lets go
    const onScroll = () => {
      const top = element.scrollTop
      const bottom = distanceToBottom(element)
      isStuck.current = bottom <= NEAR_BOTTOM_PX || (isStuck.current && top >= lastTop.current)
      previewBottom.current = isStuck.current ? null : bottom
      lastTop.current = top
    }
    const follow = () => {
      if (isStuck.current) lastTop.current = scrollToBottom(element)
      else previewBottom.current = distanceToBottom(element)
    }
    const observer = new ResizeObserver(follow)
    observer.observe(element)
    for (const child of element.children) observer.observe(child)
    element.addEventListener('scroll', onScroll)
    return () => {
      observer.disconnect()
      element.removeEventListener('scroll', onScroll)
    }
  }, [ref])

  // History can arrive after the first layout or replace an equally tall chat without a resize.
  useLayoutEffect(() => {
    if (currentKey.current !== key) {
      currentKey.current = key
      first.current = undefined
      waitingTop.current = nextStartTop.current
      previewBottom.current = null
      nextStartTop.current = null
      isStuck.current = true
    }
    const element = ref.current
    if (!element) return
    const bottom =
      first.current === undefined || before === undefined || before < first.current ? previewBottom.current : null
    first.current = before
    const top = waitingTop.current ?? (bottom === null ? null : element.scrollHeight - element.clientHeight - bottom)
    if (ready && top !== null) {
      waitingTop.current = null
      previewBottom.current = null
      element.scrollTop = typeof top === 'function' ? top(element) : top
      lastTop.current = element.scrollTop
      isStuck.current = distanceToBottom(element) <= NEAR_BOTTOM_PX
    } else if (isStuck.current) lastTop.current = scrollToBottom(element)
  }, [ready, ref, key, before])

  const release = useCallback(() => {
    waitingTop.current = null
    previewBottom.current = null
    isStuck.current = false
  }, [])

  return {
    stick,
    release,
    startNextAt: (top) => {
      nextStartTop.current = top
    },
  }
}

function distanceToBottom(element: HTMLElement) {
  return element.scrollHeight - element.scrollTop - element.clientHeight
}

function scrollToBottom(element: HTMLElement) {
  element.scrollTop = element.scrollHeight
  return element.scrollTop
}
