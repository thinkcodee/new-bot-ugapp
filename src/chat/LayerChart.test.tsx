import { cleanup, render, screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it } from 'vitest'
import type { ReplyChart } from '../../shared/replyChart'
import { strings } from '../../shared/strings'
import { LayerChart } from './LayerChart'

afterEach(cleanup)

const chart = {
  kind: 'layers',
  title: '修复发布路径',
  rows: [
    { label: '主分支', detail: '修复已合并', icon: 'code', status: 'ok' },
    { label: '正式安装包', detail: '待发布', icon: 'package', status: 'pending' },
    { label: '本机应用', detail: '正在运行旧版', icon: 'desktop', status: 'info' },
  ],
  caption: '修复尚未发布。',
} satisfies ReplyChart

const simulation = {
  label: '更新后',
  details: ['修复已合并', '包含修复', '已安装新版'],
  caption: '修复在本机生效。',
}

it('shows each layer and its current explanation without offering an unspecified simulation', () => {
  render(<LayerChart chart={chart} />)
  expect(screen.getByRole('heading', { name: chart.title })).toBeInTheDocument()
  for (const row of chart.rows) {
    expect(screen.getByText(row.label)).toBeInTheDocument()
    expect(screen.getByText(row.detail)).toBeInTheDocument()
  }
  expect(screen.getByText(chart.caption)).toBeInTheDocument()
  expect(screen.queryByRole('button')).not.toBeInTheDocument()
})

it('switches only the chosen diagram to its hypothetical result and back to the current state', async () => {
  const user = userEvent.setup()
  const words = strings().chat.chart
  const sample = { ...chart, simulation }
  render(
    <>
      <figure aria-label="甲">
        <LayerChart chart={sample} />
      </figure>
      <figure aria-label="乙">
        <LayerChart chart={sample} />
      </figure>
    </>,
  )
  const first = within(screen.getByRole('figure', { name: '甲' }))
  const second = within(screen.getByRole('figure', { name: '乙' }))
  const current = first.getByRole('button', { name: words.current })
  const simulate = first.getByRole('button', { name: words.simulate(simulation.label) })
  expect(current).toHaveAttribute('aria-pressed', 'true')
  await user.click(simulate)
  expect(simulate).toHaveAttribute('aria-pressed', 'true')
  for (const detail of simulation.details) expect(first.getByText(detail)).toBeInTheDocument()
  expect(first.getByText(simulation.caption)).toBeInTheDocument()
  expect(first.queryByText(chart.caption)).not.toBeInTheDocument()
  expect(second.getByText(chart.caption)).toBeInTheDocument()
  await user.click(current)
  expect(first.getByText('正在运行旧版')).toBeInTheDocument()
  expect(first.queryByText('已安装新版')).not.toBeInTheDocument()
})
