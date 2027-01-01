import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it } from 'vitest'
import type { ReplyChart } from '../../shared/replyChart'
import { strings } from '../../shared/strings'
import { TrendChart } from './TrendChart'

afterEach(cleanup)

const series = {
  kind: 'trend',
  title: '日用量',
  unit: '点',
  points: [
    { label: '周一', value: 37 },
    { label: '周二', value: 86 },
    { label: '周三', value: 25 },
  ],
  range: { low: 30, high: 60 },
} satisfies ReplyChart

it('opens at the peak and identifies its position relative to the reference band', () => {
  render(<TrendChart chart={series} />)
  expect(screen.getByRole('button', { name: /周二.*86/, pressed: true })).toBeVisible()
  expect(screen.getByRole('status')).toHaveTextContent(strings().chat.chart.above)
})

it('reads the selected point and its units when moving between days', async () => {
  const user = userEvent.setup()
  render(<TrendChart chart={series} />)
  await user.click(screen.getByRole('button', { name: /周三/ }))
  const reading = screen.getByRole('status')
  expect(reading).toHaveTextContent('25 点')
  expect(reading).toHaveTextContent(strings().chat.chart.below)
})

it('lets a keyboard user inspect every point even when all values are zero', async () => {
  const user = userEvent.setup()
  render(
    <TrendChart
      chart={{
        ...series,
        range: undefined,
        points: Array.from({ length: 12 }, (_, index) => ({ label: String(index + 1), value: 0 })),
      }}
    />,
  )
  await user.tab()
  await user.tab()
  await user.keyboard('{Enter}')
  expect(screen.getByRole('button', { name: /^2\D/, pressed: true })).toHaveFocus()
  expect(screen.getByRole('status')).toHaveTextContent('0 点')
  expect(screen.getByRole('status')).not.toHaveTextContent(strings().chat.chart.within)
})

it('shows the quota as a distinct measure with its own remaining amount', () => {
  render(<TrendChart chart={{ ...series, quota: { label: '本月额度', used: 620, total: 1000 } }} />)
  expect(screen.getByRole('meter', { name: '本月额度' })).toHaveAttribute('aria-valuenow', '620')
  expect(screen.getByText(/380 点/)).toBeVisible()
})

it('displays decimal quota balances without subtraction noise', () => {
  render(<TrendChart chart={{ ...series, quota: { label: '本月额度', used: 0.1, total: 0.3 } }} />)
  expect(screen.getByText(/0\.2 点/)).toBeVisible()
})
