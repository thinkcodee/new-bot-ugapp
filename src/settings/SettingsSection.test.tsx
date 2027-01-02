import { render, screen } from '@testing-library/react'
import { expect, it } from 'vitest'
import { SettingsRow } from './SettingsSection'

/**
 * jsdom 不做布局，算不出真实宽度，所以这里断言的是造成「标签被挤成竖排」的
 * 那几条 CSS 约定：左栏要能伸展（flex-1）并允许收缩（min-w-0），右栏自己收缩
 * （shrink）且允许收缩（min-w-0）。少了任何一条，超长路径就会把左栏压成一个字宽。
 */
it('keeps the label column stretchable and the control column shrinkable', () => {
  render(
    <SettingsRow label="Data directory" hint="Managed by App Center">
      <code>/var/packages/com.personal.thinkcodee.newbot/data/data</code>
    </SettingsRow>,
  )
  const label = screen.getByText('Data directory')
  // label 的父级是左栏；左栏的父级是整行
  const labelColumn = label.parentElement
  const row = labelColumn?.parentElement
  const control = row?.lastElementChild
  expect(labelColumn?.className).toContain('flex-1')
  expect(labelColumn?.className).toContain('min-w-0')
  expect(control?.className).toContain('shrink')
  expect(control?.className).toContain('min-w-0')
})

it('allows the row to wrap instead of squeezing the label', () => {
  render(<SettingsRow label="Current workspace" />)
  const label = screen.getByText('Current workspace')
  const row = label.parentElement?.parentElement
  expect(row?.className).toContain('flex-wrap')
})
