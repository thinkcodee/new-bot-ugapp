import { expect, it } from 'vitest'
import { readableReply } from './replyChartText'
import { snippetOf } from './chatSearch'

const chart = JSON.stringify({
  kind: 'trend',
  title: '本周用量',
  unit: '点',
  points: [
    { label: '周一', value: 37 },
    { label: '周二', value: 86 },
  ],
  quota: { label: '本月额度', used: 620, total: 1000 },
})
const block = '```nb-chart\n' + chart + '\n```'
it('keeps prose and the numerical details in a copied reply', () => {
  const text = readableReply('前言\n\n' + block + '\n\n**结论**')
  expect(text).toBe('前言\n\n本周用量\n周一 37 点\n周二 86 点\n本月额度 · 已用 620 / 1000 点 · 剩余 380 点\n\n**结论**')
})

it('keeps four-digit readings searchable without requiring a thousands separator', () => {
  expect(snippetOf(block, '1000')).toContainEqual({ text: '1000', marked: true })
})

it('highlights a readable chart label and value in a search excerpt', () => {
  const parts = snippetOf(block, '周二')
  expect(parts).toContainEqual({ text: '周二', marked: true })
  expect(parts.map((part) => part.text).join('')).toContain('周二 86 点')
})

it.each([
  '````markdown\n' + block + '\n````',
  '~~~md\n' + block + '\n~~~',
  block.slice(0, -1),
  block.replace('trend', 'text'),
])('leaves an example or unfinished block intact (%#)', (text) => {
  expect(readableReply(text)).toBe(text)
})

it('keeps line endings around a chart from Windows', () => {
  const text = 'a\r\n' + block.replaceAll('\n', '\r\n') + '\r\nb'
  expect(readableReply(text)).toMatch(/^a\r\n本周用量[\s\S]+点\r\nb$/)
})
