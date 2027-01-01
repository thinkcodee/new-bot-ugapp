import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { useRef } from 'react'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { useStickToBottom } from './useStickToBottom'

let resized = () => {}

beforeEach(() => {
  vi.stubGlobal(
    'ResizeObserver',
    vi.fn(function resizeObserver(callback: () => void) {
      resized = callback
      return { observe() {}, unobserve() {}, disconnect() {} }
    }),
  )
})
afterEach(cleanup)

function Scroller({ chat, ready = true, before }: { chat: string; ready?: boolean; before?: number }) {
  const ref = useRef<HTMLDivElement>(null)
  useStickToBottom(ref, chat, ready, before)
  return (
    <div ref={ref} data-testid="scroller">
      <div />
    </div>
  )
}

// jsdom lays nothing out: give the scroller a 100px window onto `contentHeight` of content, then report that first
// layout the way a real ResizeObserver does once it starts observing
function layOut(element: HTMLElement, contentHeight: { value: number }) {
  Object.defineProperty(element, 'clientHeight', { value: 100 })
  Object.defineProperty(element, 'scrollHeight', { get: () => contentHeight.value })
  act(() => resized())
}

it('follows growing content while scrolled to the bottom', () => {
  const contentHeight = { value: 300 }
  render(<Scroller chat="a" />)
  const scroller = screen.getByTestId('scroller')
  layOut(scroller, contentHeight)
  contentHeight.value = 500
  act(() => resized())
  expect(scroller.scrollTop).toBe(500)
})

it('stays where the user scrolled up to when content grows', () => {
  const contentHeight = { value: 300 }
  render(<Scroller chat="a" />)
  const scroller = screen.getByTestId('scroller')
  layOut(scroller, contentHeight)
  scroller.scrollTop = 50
  fireEvent.scroll(scroller)
  contentHeight.value = 500
  act(() => resized())
  expect(scroller.scrollTop).toBe(50)
})

it('keeps following when content grows again before its own scroll is reported', () => {
  const contentHeight = { value: 300 }
  render(<Scroller chat="a" />)
  const scroller = screen.getByTestId('scroller')
  layOut(scroller, contentHeight)
  contentHeight.value = 500
  act(() => resized())
  contentHeight.value = 700
  fireEvent.scroll(scroller)
  act(() => resized())
  expect(scroller.scrollTop).toBe(700)
})

it('keeps following after sending when the sent message shows up before the scroll is reported', () => {
  const contentHeight = { value: 300 }
  let stick = () => {}
  function Sender() {
    const ref = useRef<HTMLDivElement>(null)
    stick = useStickToBottom(ref, 'a').stick
    return (
      <div ref={ref} data-testid="scroller">
        <div />
      </div>
    )
  }
  render(<Sender />)
  const scroller = screen.getByTestId('scroller')
  layOut(scroller, contentHeight)
  scroller.scrollTop = 50
  fireEvent.scroll(scroller)
  act(() => stick())
  contentHeight.value = 500
  fireEvent.scroll(scroller)
  act(() => resized())
  expect(scroller.scrollTop).toBe(500)
})

it('starts at the bottom again when another chat opens', () => {
  const contentHeight = { value: 300 }
  const { rerender } = render(<Scroller chat="a" />)
  const scroller = screen.getByTestId('scroller')
  layOut(scroller, contentHeight)
  scroller.scrollTop = 50
  fireEvent.scroll(scroller)
  rerender(<Scroller chat="b" />)
  expect(scroller.scrollTop).toBe(300)
})

it('opens the next chat where it was asked to, and stays there when content grows', () => {
  const contentHeight = { value: 300 }
  let startNextAt = (_top: number) => {}
  function Returner({ chat }: { chat: string }) {
    const ref = useRef<HTMLDivElement>(null)
    startNextAt = useStickToBottom(ref, chat).startNextAt
    return (
      <div ref={ref} data-testid="scroller">
        <div />
      </div>
    )
  }
  const { rerender } = render(<Returner chat="a" />)
  const scroller = screen.getByTestId('scroller')
  layOut(scroller, contentHeight)
  startNextAt(80)
  rerender(<Returner chat="b" />)
  expect(scroller.scrollTop).toBe(80)
  contentHeight.value = 500
  act(() => resized())
  expect(scroller.scrollTop).toBe(80)
  rerender(<Returner chat="c" />)
  expect(scroller.scrollTop).toBe(500)
})

it('scrolls to loaded history even when it replaces an equally tall chat within one frame', () => {
  const contentHeight = { value: 900 }
  const { rerender } = render(<Scroller chat="a" />)
  const element = screen.getByTestId('scroller')
  layOut(element, contentHeight)
  contentHeight.value = 0
  rerender(<Scroller chat="b" ready={false} />)
  contentHeight.value = 900
  // Both commits happened between resize deliveries. No net size change to observe.
  rerender(<Scroller chat="b" />)
  expect(element.scrollTop).toBe(900)
})

it('keeps the same distance from the end when the reader has already scrolled up in a preview', () => {
  const { rerender } = render(<Scroller chat="a" ready={false} />)
  const element = screen.getByTestId('scroller')
  const height = { value: 900 }
  layOut(element, height)
  element.scrollTop = 600
  fireEvent.scroll(element)
  height.value = 88_100
  rerender(<Scroller chat="a" />)
  expect(element.scrollTop).toBe(87_800)
  height.value += 200
  act(() => resized())
  expect(element.scrollTop).toBe(87_800)
  rerender(<Scroller chat="b" />)
  expect(element.scrollTop).toBe(height.value)
})

it('restores a return position after an evicted conversation has reloaded, only for that chat', () => {
  let startNextAt = (_top: number) => {}
  function Returner({ chat, ready }: { chat: string; ready: boolean }) {
    const ref = useRef<HTMLDivElement>(null)
    startNextAt = useStickToBottom(ref, chat, ready).startNextAt
    return <div ref={ref} data-testid="scroller" />
  }
  const { rerender } = render(<Returner chat="a" ready />)
  const element = screen.getByTestId('scroller')
  const height = { value: 100 }
  layOut(element, height)
  startNextAt(600)
  rerender(<Returner chat="b" ready={false} />)
  element.scrollTop = 0
  height.value = 1200
  rerender(<Returner chat="b" ready />)
  expect(element.scrollTop).toBe(600)
  startNextAt(450)
  rerender(<Returner chat="c" ready={false} />)
  rerender(<Returner chat="d" ready />)
  expect(element.scrollTop).toBe(1200)
})

it('preserves the reading position as older pages are added at the start', () => {
  const { rerender } = render(<Scroller chat="a" before={65} />)
  const element = screen.getByTestId('scroller')
  const height = { value: 900 }
  layOut(element, height)
  element.scrollTop = 100
  fireEvent.scroll(element)
  height.value = 2100
  rerender(<Scroller chat="a" before={33} />)
  expect(element.scrollTop).toBe(1300)
  element.scrollTop = 220
  fireEvent.scroll(element)
  height.value = 3900
  rerender(<Scroller chat="a" />)
  expect(element.scrollTop).toBe(2020)
})
