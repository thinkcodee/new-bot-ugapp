import { type RefObject, useEffect, useEffectEvent } from 'react'

const NEAR_TOP_PX = 480

export function useEarlierRows(
  ref: RefObject<HTMLElement | null>,
  key: string,
  before: number | undefined,
  target: number | undefined,
  load?: (through?: number) => void,
  nonce?: number,
) {
  const read = useEffectEvent((...args: [through?: number]) => load?.(...args))
  const missing = before !== undefined && target !== undefined && target < before ? target : undefined
  const jump = missing === undefined ? undefined : `${key}:${missing}:${nonce ?? 0}`
  useEffect(() => {
    if (jump !== undefined && missing !== undefined) read(missing)
  }, [jump, missing])

  const page = before !== undefined ? `${key}:${before}` : undefined
  useEffect(() => {
    const viewport = ref.current
    if (!viewport || page === undefined) return
    let top = viewport.scrollTop
    const onScroll = () => {
      const previous = top
      top = viewport.scrollTop
      if (top < previous && top < NEAR_TOP_PX) read()
    }
    viewport.addEventListener('scroll', onScroll)
    return () => viewport.removeEventListener('scroll', onScroll)
  }, [ref, page])
}
