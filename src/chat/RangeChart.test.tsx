import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, expect, it } from 'vitest'
import { strings } from '../../shared/strings'
import { RangeChart } from './RangeChart'

afterEach(cleanup)

const reading = { label: '温差', unit: '°C', min: -10, max: 10, low: -3, high: 5 }

it.each([
  [-6, 'below'],
  [-3, 'within'],
  [5, 'within'],
  [8, 'above'],
] as const)('shows the reading %s against the inclusive limits as %s', (value, status) => {
  render(<RangeChart chart={{ kind: 'range', rows: [{ ...reading, value }] }} />)
  expect(screen.getByRole('meter', { name: reading.label })).toHaveAttribute(
    'aria-valuetext',
    expect.stringContaining(strings().chat.chart[status]),
  )
  expect(screen.getByText(strings().chat.chart[status])).toBeVisible()
})

it('keeps the scale separate from the reference limits for each reading', () => {
  render(
    <RangeChart
      chart={{
        kind: 'range',
        rows: [
          { ...reading, value: 0 },
          { label: '首字延迟', unit: 'ms', min: 0, max: 1000, value: 680, low: 0, high: 500 },
        ],
      }}
    />,
  )
  const delay = screen.getByRole('meter', { name: '首字延迟' })
  expect(delay).toHaveAttribute('aria-valuenow', '680')
  expect(delay).toHaveAttribute('aria-valuemax', '1000')
  expect(screen.getByText(/0–500 ms/)).toBeVisible()
})

it('gives the reference interval once between the two ends of the scale', () => {
  render(<RangeChart chart={{ kind: 'range', rows: [{ ...reading, value: 2 }] }} />)
  expect(screen.getByText('-10')).toBeVisible()
  expect(screen.getByText('10')).toBeVisible()
  expect(screen.getByText(/-3–5 °C/)).toBeVisible()
  expect(screen.queryByText('-3')).toBeNull()
  expect(screen.queryByText('5')).toBeNull()
})
