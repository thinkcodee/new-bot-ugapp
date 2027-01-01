import { act, cleanup, render, screen } from '@testing-library/react'
import { useRef } from 'react'
import { afterEach, expect, it, vi } from 'vitest'
import { usePageWindow } from './usePageWindow'

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
  vi.unstubAllGlobals()
})

function Transcript({ count, target = -1 }: { count: number; target?: number }) {
  const scroll = useRef<HTMLDivElement>(null)
  const { list, ranges } = usePageWindow({ scroll, count, tail: 2, estimate: 2000, target })
  return (
    <div ref={scroll} role="log">
      <div ref={list}>
        {ranges.map(({ start, end, height }) => (
          <div key={start} data-page={start} data-end={end} style={{ height: height || undefined }}>
            {height ? null : <button type="button">{start + 1}</button>}
            {start === 0 && !height && (
              <div data-page="899" data-end="900">
                已展开的汇报
              </div>
            )}
          </div>
        ))}
      </div>
    </div>
  )
}

function readTranscript() {
  let visible = () => {}
  vi.stubGlobal(
    'IntersectionObserver',
    vi.fn(function observer(callback: () => void) {
      visible = callback
      return { observe() {}, disconnect() {} }
    }),
  )
  const { rerender } = render(<Transcript count={2000} />)
  const viewport = screen.getByRole('log')
  vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(function bounds(this: Element) {
    if (this === viewport) return new DOMRect(0, 0, 500, 600)
    if (this.textContent === '已展开的汇报') return new DOMRect(0, -viewport.scrollTop, 500, 240)
    const start = Number(this.getAttribute('data-page'))
    const end = Number(this.getAttribute('data-end'))
    return new DOMRect(0, start * 2000 - viewport.scrollTop, 500, (end - start) * 2000)
  })
  const jump = (page: number) => {
    viewport.scrollTop = (page - 1) * 2000 + 1000
    act(() => visible())
  }
  return { jump, search: (page: number) => rerender(<Transcript count={2000} target={page - 1} />) }
}

it('loads a page in the middle of a large gap, recycles it and keeps the last messages available', () => {
  const { jump } = readTranscript()
  expect(screen.getAllByRole('button')).toHaveLength(2)
  jump(900)
  expect(screen.getByRole('button', { name: '900' })).toBeInTheDocument()
  jump(1)
  expect(screen.queryByRole('button', { name: '900' })).not.toBeInTheDocument()
  expect(screen.getByRole('button', { name: '1' })).toBeInTheDocument()
  expect(screen.getByRole('button', { name: '2000' })).toBeInTheDocument()
})

it('keeps an offscreen control with keyboard focus until focus moves away', () => {
  const { jump } = readTranscript()
  jump(5)
  const first = screen.getByRole('button', { name: '5' })
  first.focus()
  jump(70)
  expect(first).toHaveFocus()
  screen.getByRole('button', { name: '70' }).focus()
  jump(1000)
  expect(first).not.toBeInTheDocument()
})

it('keeps expanded reports mounted while the reader scrolls away', () => {
  const { jump } = readTranscript()
  jump(5)
  const report = screen.getByRole('button', { name: '5' })
  report.setAttribute('aria-expanded', 'true')
  jump(70)
  expect(report).toBeInTheDocument()
  report.setAttribute('aria-expanded', 'false')
  jump(1)
  expect(report).not.toBeInTheDocument()
})

it('keeps a report opened in a previously measured page until it closes after the next search', () => {
  const { jump, search } = readTranscript()
  jump(5)
  jump(70)
  expect(screen.queryByRole('button', { name: '5' })).not.toBeInTheDocument()
  search(5)
  const report = screen.getByRole('button', { name: '5' })
  report.setAttribute('aria-expanded', 'true')
  search(900)
  jump(900)
  expect(report).toBeInTheDocument()
  report.setAttribute('aria-expanded', 'false')
  jump(1200)
  expect(report).not.toBeInTheDocument()
})

it('anchors the chat to its own page even when an open report contains the same page number', () => {
  const { jump } = readTranscript()
  jump(1)
  screen.getByRole('button', { name: '1' }).focus()
  jump(900)
  expect(screen.getByRole('log').scrollTop).toBe(899 * 2000 + 1000)
})

it('keeps the visible search hit fixed when the placeholder above it shrinks', () => {
  let visible = () => {}
  vi.stubGlobal(
    'IntersectionObserver',
    vi.fn(function observer(callback: () => void) {
      visible = callback
      return { observe() {}, disconnect() {} }
    }),
  )
  render(<Transcript count={4} target={1} />)
  const viewport = screen.getByRole('log')
  viewport.scrollTop = 1800
  vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(function bounds(this: Element) {
    if (this === viewport) return new DOMRect(0, 0, 500, 600)
    const first = this.parentElement?.firstElementChild
    const height = first?.childElementCount ? 500 : 2000
    const index = Number(this.getAttribute('data-page'))
    const top = index === 0 ? 0 : height + (index - 1) * 2000
    return new DOMRect(0, top - viewport.scrollTop, 500, index === 0 ? height : 2000)
  })
  act(() => visible())
  expect(viewport.scrollTop).toBe(300)
})
