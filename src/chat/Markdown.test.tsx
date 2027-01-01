import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import type { ReactElement } from 'react'
import { afterEach, expect, it, vi } from 'vitest'
import { Markdown, StreamingMarkdown } from './Markdown'
import { NavigationContext } from '../NavigationContext'
import { MentionContext } from './MentionContext'
import { createStreamedReplies, useStreamedReply } from './streamedReplies'

afterEach(cleanup)

const LIBRARY_IMAGE = '/Users/me/data/library/UI参考/海报 1.png'
const LIBRARY_IMAGE_URL = 'file:///Users/me/data/library/UI%E5%8F%82%E8%80%83/%E6%B5%B7%E6%8A%A5%201.png'

const SKILL = {
  name: 'pdf',
  description: 'For PDFs.',
  source: { kind: 'local' as const, root: '/x', path: '/x' },
  installedAt: 1,
  fileCount: 1,
  scripts: [],
  isUserInvoked: false,
  uses: 0,
  lastUsedAt: null,
}

function renderReply(text: string | ReactElement, openFile = vi.fn(), openSkill = vi.fn()) {
  render(
    <NavigationContext
      value={{
        openBot: vi.fn(),
        openMessage: vi.fn(),
        openFlow: vi.fn(),
        openFlows: vi.fn(),
        openDuty: vi.fn(),
        openSkill,
        openSkillFiles: vi.fn(),
        openMiniApp: vi.fn(),
        openTask: vi.fn(),
      }}
    >
      <MentionContext
        value={{
          chatBotId: 'chief',
          bots: [],
          open: vi.fn(),
          flows: [],
          miniApps: [],
          thumbUrl: () => '',
          attachmentUrl: (path) => `attachment:${path}`,
          openFile,
          skills: [
            { ...SKILL, botId: 'chief' },
            { ...SKILL, botId: 'balance' },
          ],
        }}
      >
        {typeof text === 'string' ? <Markdown text={text} /> : text}
      </MentionContext>
    </NavigationContext>,
  )
  return openFile
}

it('bolds a phrase that ends in Chinese punctuation and runs straight into more text', () => {
  render(<Markdown text="**「没找到」**是指路径写错了" />)
  expect(screen.getByText('「没找到」', { selector: 'strong' })).toBeInTheDocument()
})

it.each([
  [LIBRARY_IMAGE_URL, LIBRARY_IMAGE],
  ['海报/初稿%20%231.PNG', '海报/初稿 #1.PNG'],
  ['</Users/me/海报 1.webp>', '/Users/me/海报 1.webp'],
  ['file:///E:/生图专用/图%201.jpg', 'E:/生图专用/图 1.jpg'],
  ['<E:\\图片\\_草稿\\图 1.jpeg>', 'E:/图片/_草稿/图 1.jpeg'],
  ['E:/project/海报.gif', 'E:/project/海报.gif'],
])('loads %s through the attachment service using the decoded local path', (target, path) => {
  renderReply(`![海报](${target})`)
  expect(screen.getByRole('img', { name: '海报' })).toHaveAttribute('src', `attachment:${path}`)
})

it.each([
  'https://example.com/a.png',
  '//example.com/a.png',
  'file://host/share/a.png',
  '%5C%5Chost%5Cshare%5Ca.png',
  'data:image/png;base64,AAAA',
  'javascript:alert(1)',
  'a%00.png',
  'a%FF.png',
  'file:///library/report.pdf',
  'file:///library/%2e%2e/secret.png',
  'E:\\library\\..\\secret.png',
  'image.svg',
])('leaves %s as the description without loading it or offering a preview', (target) => {
  renderReply(`![海报](${target})`)
  expect(screen.queryByRole('img')).not.toBeInTheDocument()
  expect(screen.queryByRole('button')).not.toBeInTheDocument()
  expect(screen.getByText('海报')).toBeInTheDocument()
})

it('removes the broken preview and keeps the description when an image is unavailable on a device', () => {
  renderReply(`![海报](${LIBRARY_IMAGE_URL})`)
  fireEvent.error(screen.getByRole('img'))
  expect(screen.getByText(/海报/)).toBeVisible()
  expect(screen.queryByRole('button')).toBeNull()
  expect(screen.queryByRole('img')).toBeNull()
})

it('opens the file a file:// link points to', () => {
  const openFile = renderReply(`[原图链接](${LIBRARY_IMAGE_URL})`)
  fireEvent.click(screen.getByRole('button', { name: '原图链接' }))
  expect(openFile).toHaveBeenCalledWith(LIBRARY_IMAGE)
})

it.each([
  ['082-平台组件使用说明.md', '082-平台组件使用说明.md'],
  ['报告/周报%20%231.md#摘要', '报告/周报 #1.md'],
  ['notes%5Cfile.md', 'notes\\file.md'],
  ['/Users/me/library/说明.md', '/Users/me/library/说明.md'],
  ['C:/data/library/说明.md', 'C:/data/library/说明.md'],
  ['file:///C:/data/library/说明.md', 'C:/data/library/说明.md'],
  ['C:\\data\\library\\说明.md', 'C:/data/library/说明.md'],
  ['C:\\Users\\alice\\.new-bot\\data\\library\\说明.md', 'C:/Users/alice/.new-bot/data/library/说明.md'],
  ['C:\\_files\\报告%20%231.md', 'C:/_files/报告 #1.md'],
  ['<C:\\Users\\alice\\.new-bot\\项目 1.md>', 'C:/Users/alice/.new-bot/项目 1.md'],
])('opens %s through the library using the target rather than the displayed name', (target, path) => {
  const openFile = renderReply(`[查看说明](${target})`)
  fireEvent.click(screen.getByRole('button', { name: '查看说明' }))
  expect(openFile).toHaveBeenCalledWith(path)
})

it('copies the Windows path from a reference link without changing an inline code sample', async () => {
  const user = userEvent.setup()
  const path = 'D:\\工作\\.new-bot\\data\\library\\周报.md'
  const example = `[示例](${path})`
  renderReply(`[周报][file]\n\n\`${example}\`\n\n[file]: ${path}`)
  expect(screen.getByRole('code')).toHaveTextContent(example)
  await user.pointer({ target: screen.getByRole('button', { name: '周报' }), keys: '[MouseRight]' })
  await user.click(screen.getByRole('menuitem', { name: '复制路径' }))
  expect(await navigator.clipboard.readText()).toBe('D:/工作/.new-bot/data/library/周报.md')
})

it('keeps parent directories in Windows paths out of the library links', () => {
  renderReply('[越界](C:\\library\\..\\私有.md)')
  expect(screen.queryByRole('button')).toBeNull()
})

it('copies the decoded path from the file menu without opening the file', async () => {
  const user = userEvent.setup()
  const openFile = renderReply(`[原图](${LIBRARY_IMAGE_URL})`)
  await user.pointer({ target: screen.getByRole('button', { name: '原图' }), keys: '[MouseRight]' })
  await user.click(screen.getByRole('menuitem', { name: '复制路径' }))
  expect(await navigator.clipboard.readText()).toBe(LIBRARY_IMAGE)
  await waitFor(() => expect(screen.getByRole('menuitem', { name: '已复制' })).toBeVisible())
  expect(openFile).not.toHaveBeenCalled()
})

it('keeps web URLs ending in file extensions as external links', () => {
  const url = 'https://example.com/guide.md'
  renderReply(`[网页](${url})`)
  expect(screen.getByRole('link', { name: '网页' })).toHaveAttribute('href', url)
})

it('leaves invalid and unsafe file targets as plain text', () => {
  renderReply(
    '[无效](%FF.md) [越界](%2e%2e/私有.md) [共享](file://host/share.md) [脚本](javascript:alert(1)) [换行](a%0Ab.md)',
  )
  expect(screen.getByText(/无效/)).toHaveTextContent('无效 越界 共享 脚本 换行')
  expect(screen.queryByRole('link')).toBeNull()
  expect(screen.queryByRole('button')).toBeNull()
})

it('opens a library image at full size when clicked', () => {
  renderReply(`![海报](${LIBRARY_IMAGE_URL})`)
  const preview = screen.getByRole('button', { name: '查看 海报', expanded: false })
  fireEvent.click(preview)
  expect(preview).toHaveAttribute('aria-expanded', 'true')
  expect(screen.getByRole('dialog', { name: '海报' })).toBeInTheDocument()
})

it('defers offscreen reply images and lets the browser decode them asynchronously', () => {
  renderReply('![海报](images/poster.png)')
  expect(screen.getByRole('img')).toHaveAttribute('loading', 'lazy')
  expect(screen.getByRole('img')).toHaveAttribute('decoding', 'async')
})

it('previews a linked local image without opening the enclosing file link', async () => {
  const openFile = renderReply('[![海报](图片/海报.png)](说明.md)')
  fireEvent.click(screen.getByRole('button', { name: '查看 海报' }))
  expect(openFile).not.toHaveBeenCalled()
  await waitFor(() => expect(screen.getByRole('dialog', { name: '海报' })).toBeVisible())
})

it("opens a skill named in a reply, the chat's own unless the link says whose", () => {
  const openSkill = vi.fn()
  renderReply('用 [pdf](skill:pdf) 和 [pdf](skill:balance/pdf)', vi.fn(), openSkill)
  const [own, theirs] = screen.getAllByRole('button', { name: 'pdf' })
  fireEvent.click(own)
  fireEvent.click(theirs)
  expect(openSkill.mock.calls).toEqual([
    ['chief', 'pdf'],
    ['balance', 'pdf'],
  ])
})

it('leaves a skill no bot has as plain text', () => {
  renderReply('[xlsx](skill:xlsx)')
  expect(screen.queryByRole('button')).toBeNull()
  expect(screen.getByText('xlsx')).toBeInTheDocument()
})

it('aligns numeric columns including the header and leaves mixed values alone', () => {
  render(
    <Markdown
      text={
        '| 仓库 | 新增 | 趋势 | 备注 |\n| --- | --- | --- | --- |\n| A | +1,200 | −18.6% | 12 |\n| B | — | 4% | 暂缺 |\n| **合计** | **1,200** | — | |'
      }
    />,
  )
  for (const value of ['新增', '趋势']) {
    expect(screen.getByRole('columnheader', { name: value })).toHaveStyle({ textAlign: 'right' })
  }
  for (const value of ['+1,200', '−18.6%', '1,200']) {
    expect(screen.getByRole('cell', { name: value })).toHaveStyle({ textAlign: 'right' })
  }
  expect(screen.getByRole('cell', { name: '12' })).not.toHaveStyle({ textAlign: 'right' })
})

it('respects explicit Markdown alignment even on numeric columns', () => {
  render(<Markdown text={'| A | B |\n| :--- | :---: |\n| 12 | 34 |'} />)
  expect(screen.getByRole('cell', { name: '12' })).toHaveStyle({ textAlign: 'left' })
  expect(screen.getByRole('cell', { name: '34' })).toHaveStyle({ textAlign: 'center' })
})

it('preserves search highlighting, a nested list and a code sample around a table', () => {
  render(
    <Markdown
      text={
        '## 统计\n\n| 仓库 | 总数 |\n| --- | --- |\n| 桌面端 | **7,901** |\n\n1. 检查\n   - 记录\n\n```\n| a | b |\n|---|---|\n```'
      }
      highlight="901"
    />,
  )
  expect(screen.getAllByRole('table')).toHaveLength(1)
  expect(screen.getByRole('heading', { level: 2 })).toHaveTextContent('统计')
  expect(screen.getByText('901', { selector: 'mark' })).toBeInTheDocument()
  expect(screen.getByRole('columnheader', { name: '总数' })).toHaveStyle({ textAlign: 'right' })
  expect(screen.getAllByRole('list')).toHaveLength(2)
  expect(screen.getByRole('code')).toHaveTextContent('| a | b |')
})

it('turns consecutive bold numbered leads into a list without losing the rest of each paragraph', () => {
  render(<Markdown text={'**1. 桌面端** 有新版本。\n\n**2. 插件** 有修复。\n\n**4. 其他**'} />)
  const items = screen.getAllByRole('listitem')
  expect(items).toHaveLength(2)
  expect(items[0]).toHaveTextContent('桌面端 有新版本。')
  expect(items[1]).toHaveTextContent('插件 有修复。')
  expect(screen.getByText('4. 其他')).toBeVisible()
})

it('leaves a single bold number in a normal paragraph', () => {
  render(<Markdown text={'**1. 这是一行**\n\n**3. 不连续**'} />)
  expect(screen.queryByRole('list')).toBeNull()
  expect(screen.getByText('1. 这是一行')).toBeVisible()
})

it('exposes a search match in a report even when the table would normally be folded', () => {
  render(
    <Markdown
      text={'| 金额 |\n| --- |\n| 10 |\n| 20 |\n| 30 |\n| 40 |\n| 50 |'}
      highlight="50"
      onExpandTable={vi.fn()}
    />,
  )
  expect(screen.getByText('50', { selector: 'mark' })).toBeVisible()
  expect(screen.getByRole('table')).toBeVisible()
})

const TABLE_HEADER = '| 城市 | 数量 |\n| --- | --- |\n'
const FULL_ROWS = '| A | **12** |\n| B | 23 |\n'.repeat(25)

it('keeps completed rows and realigns a numeric column when the next streamed cell changes', () => {
  const prefix = TABLE_HEADER + FULL_ROWS
  const view = render(<StreamingMarkdown text={prefix} />)
  expect(screen.getByRole('columnheader', { name: '数量' })).toHaveStyle({ textAlign: 'right' })
  view.rerender(<StreamingMarkdown text={prefix + '| C | 暂'} />)
  expect(screen.getByRole('columnheader', { name: '数量' })).not.toHaveStyle({ textAlign: 'right' })
  view.rerender(<StreamingMarkdown text={prefix + '| C | 暂缺 |\n| D | 99 |\n'} />)
  expect(screen.getAllByRole('row')).toHaveLength(53)
  expect(screen.getByRole('cell', { name: '暂缺' })).toBeVisible()
  expect(screen.getByRole('cell', { name: '99' })).toBeVisible()
})

it('renders the same table, label and subsequent content during streaming and after completion', () => {
  const prefix = '**报表**\n\n' + TABLE_HEADER + FULL_ROWS
  const view = render(<StreamingMarkdown text={prefix} />)
  const table = screen.getByRole('table')
  for (const end of ['\n**结论**', '\n**结论**\n\n说明', '\n' + TABLE_HEADER + '| X | 1 |']) {
    const text = prefix + end
    view.rerender(<StreamingMarkdown text={text} />)
    expect(screen.getAllByRole('table')[0]).toBe(table)
    const final = render(<Markdown text={text} />)
    expect(view.container.innerHTML).toEqual(final.container.innerHTML)
    final.unmount()
  }
})

function renderStream(text: string) {
  const replies = createStreamedReplies()
  replies.set('chief', text)
  function Stream() {
    return <StreamingMarkdown text={useStreamedReply(replies, 'chief')} />
  }
  const open = renderReply(<Stream />)
  return {
    open,
    append: (suffix: string) =>
      act(() => {
        replies.set('chief', text + suffix)
      }),
  }
}

it('resolves a reference definition that arrives after a table has finished streaming', () => {
  const { open, append } = renderStream(TABLE_HEADER + FULL_ROWS + '| [报告][file] | 2 |\n\n')
  append('[file]: latest.md')
  fireEvent.click(screen.getByRole('button', { name: '报告' }))
  expect(open).toHaveBeenCalledWith('latest.md')
})

it('keeps an image preview open when the streamed table closes', async () => {
  const { append } = renderStream(TABLE_HEADER + FULL_ROWS + '| ![图](plot.png) | 2 |\n')
  fireEvent.click(screen.getByRole('button', { name: '查看 图' }))
  append('\n说明')
  await waitFor(() => expect(screen.getByRole('dialog', { name: '图' })).toBeVisible())
})

it('discards a cached table if the reply is rewritten or turns into fenced code', () => {
  const prefix = TABLE_HEADER + FULL_ROWS
  const view = render(<StreamingMarkdown text={prefix} />)
  view.rerender(<StreamingMarkdown text={TABLE_HEADER + '| D | 6 |'} />)
  expect(screen.getAllByRole('row')).toHaveLength(2)
  view.rerender(<StreamingMarkdown text={'~~~\n' + prefix + '\n~~~'} />)
  expect(screen.queryByRole('table')).toBeNull()
  expect(screen.getByRole('code')).toHaveTextContent('| 城市 | 数量 |')
})

const CHART_ROW = { label: '首字延迟', unit: 'ms', value: 680, min: 0, max: 1000, low: 0, high: 500 }
const CHART_JSON = JSON.stringify({ kind: 'range', rows: [CHART_ROW] })
const CHART_OPEN = '```nb-chart\n' + CHART_JSON
const CHART_BLOCK = CHART_OPEN + '\n```'

it('places a range figure between the conclusion and the next step', () => {
  render(<Markdown text={`**响应慢了**\n\n${CHART_BLOCK}\n\n检查网络。`} />)
  expect(screen.getByRole('figure')).toHaveTextContent('首字延迟')
  expect(screen.getByText('响应慢了')).toBeVisible()
  expect(screen.getByText('检查网络。')).toBeVisible()
  expect(screen.queryByRole('code')).toBeNull()
})

it('recognizes a top-level chart after Markdown fence indentation', () => {
  const text = CHART_BLOCK.split('\n')
    .map((line) => '   ' + line)
    .join('\n')
  render(<Markdown text={'延迟偏高。\n\n' + text} />)
  expect(screen.getByRole('meter', { name: '首字延迟' })).toBeVisible()
})

it('waits for the explicit closing fence before drawing a streamed chart after a long table', () => {
  const prefix = TABLE_HEADER + FULL_ROWS
  const view = render(<StreamingMarkdown text={prefix} />)
  view.rerender(<StreamingMarkdown text={prefix + '\n' + CHART_OPEN} />)
  expect(screen.getByRole('status')).toHaveTextContent('正在绘图')
  expect(screen.queryByRole('figure')).toBeNull()
  expect(screen.queryByRole('code')).toBeNull()
  view.rerender(<StreamingMarkdown text={prefix + '\n' + CHART_BLOCK} />)
  expect(screen.getByRole('table')).toBeVisible()
  expect(screen.getByRole('figure')).toBeVisible()
})

it.each([
  CHART_OPEN,
  CHART_BLOCK.replace('nb-chart', 'json'),
  CHART_BLOCK.replace('680', '-90'),
  '````md\n' + CHART_BLOCK + '\n````',
  '> ' + CHART_BLOCK.replaceAll('\n', '\n> '),
])('keeps a truncated, ordinary, invalid or nested block readable as code (%#)', (text) => {
  render(<Markdown text={text} />)
  expect(screen.queryByRole('figure')).toBeNull()
  expect(screen.getByRole('code')).toHaveTextContent('首字延迟')
})

it('shows highlighted text for a matching value inside a chart', () => {
  render(<Markdown text={CHART_BLOCK} highlight="680" />)
  expect(screen.getByText('680', { selector: 'mark' })).toBeVisible()
})

it('can locate the outer limit of a chart scale by its original digits', () => {
  render(<Markdown text={CHART_BLOCK} highlight="1000" />)
  expect(screen.getByText('1000', { selector: 'mark' })).toBeVisible()
})

it('opens matching data without repeating the chart and restores the visual on demand', async () => {
  const user = userEvent.setup()
  render(<Markdown text={CHART_BLOCK} highlight="首字延迟" />)
  expect(screen.queryByRole('meter')).toBeNull()
  await user.click(screen.getByRole('button', { name: '查看图表' }))
  expect(screen.getByRole('meter')).toBeVisible()
  await user.click(screen.getByRole('button', { name: '查看图表数据' }))
  expect(screen.getByText('首字延迟', { selector: 'mark' })).toBeVisible()
})

it('keeps a selected day when prose continues streaming after the figure', async () => {
  const text =
    '```nb-chart\n' +
    JSON.stringify({
      kind: 'trend',
      title: '流量',
      unit: 'GB',
      points: [
        { label: 'A', value: 1 },
        { label: 'B', value: 2 },
      ],
    }) +
    '\n```'
  const view = render(<StreamingMarkdown text={text} />)
  const first = screen.getByRole('button', { name: /A · 1 GB/ })
  await userEvent.setup().click(first)
  view.rerender(<StreamingMarkdown text={text + '\n\n新的结论'} />)
  expect(first).toHaveAttribute('aria-pressed', 'true')
  expect(first).toBeVisible()
})

it('displays chart labels strictly as text', () => {
  render(<Markdown text={CHART_BLOCK.replace('首字延迟', '<button>go')} />)
  expect(screen.getByText('<button>go')).toBeVisible()
  expect(screen.queryByRole('button', { name: 'go' })).toBeNull()
})

it('draws at most one chart and keeps any extra block available as code', () => {
  render(<Markdown text={CHART_BLOCK + '\n\n' + CHART_BLOCK} />)
  expect(screen.getAllByRole('figure')).toHaveLength(1)
  expect(screen.getByRole('code')).toHaveTextContent(CHART_JSON)
})
