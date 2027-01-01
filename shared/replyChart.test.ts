import { expect, it } from 'vitest'
import { chartNumber, chartRemaining, chartStatus, parseReplyChart } from './replyChart'

const row = { label: 'Speed', unit: 'ms', value: 680, min: 0, max: 1000, low: 0, high: 500 }
const range = { kind: 'range', rows: [row] }
const points = [
  { label: 'Mon', value: 0 },
  { label: 'Tue', value: 4 },
]
const trend = { kind: 'trend', title: 'Use', unit: 'GB', points }
const layer = { label: 'One', icon: 'code', status: 'ok', detail: 'Saved' }
const layers = {
  kind: 'layers',
  title: 'Updates',
  rows: [layer, { ...layer, label: 'Two' }, { ...layer, label: 'Three' }],
  caption: 'Installed',
}

it.each([range, trend, layers])('decodes a valid $kind chart without losing its data', (chart) => {
  expect(parseReplyChart(JSON.stringify(chart))).toEqual(chart)
})

it.each([
  { ...range, rows: [] },
  { ...range, rows: [row, row] },
  { ...range, rows: [1, 2, 3, 4].map((index) => ({ ...row, label: String(index) })) },
  ...[
    { unit: '' },
    { label: 'a\nb' },
    { low: 600, high: 300 },
    { value: 1001 },
    { min: 1 },
    { max: 400 },
    { value: '40' },
    { label: 'x'.repeat(19) },
  ].map((extra) => ({ ...range, rows: [{ ...row, ...extra }] })),
  { ...trend, points: points.slice(1) },
  { ...trend, points: [...points, points[0]] },
  { ...trend, range: { low: -1, high: 2 } },
  { ...trend, points: [{ label: 'Mon', value: -1 }, points[1]] },
  { ...trend, points: Array.from({ length: 13 }, (_, value) => ({ label: String(value), value })) },
  { ...trend, quota: { label: 'quota', used: 4, total: 3 } },
  { ...trend, quota: { label: 'quota', used: 0, total: 0 } },
  { ...layers, rows: layers.rows.slice(1) },
  { ...layers, rows: layers.rows.map((item) => ({ ...item, icon: 'svg' })) },
  { ...layers, simulation: { label: 'next', details: ['a', 'b'], caption: 'ok' } },
  { ...range, html: '<p>' },
  { ...range, kind: 'unsupported' },
])('rejects unsupported or inconsistent chart data (%#)', (payload) => {
  expect(parseReplyChart(JSON.stringify(payload))).toBeUndefined()
})

it.each(['{', JSON.stringify(range).replace('680', '1e400'), ' '.repeat(4096) + JSON.stringify(range)])(
  'rejects invalid or oversized input (%#)',
  (source) => {
    expect(parseReplyChart(source)).toBeUndefined()
  },
)

it('keeps boundary readings within the reference interval', () => {
  expect([0, 500].map((value) => chartStatus(value, row))).toEqual(['within', 'within'])
})

it('keeps a small non-zero reading distinct from zero', () => {
  expect(chartNumber(0.00012)).toBe('0.00012')
})

it('keeps every digit when subtracting whole quota amounts', () => {
  expect(chartRemaining({ total: Number.MAX_SAFE_INTEGER, used: 2 })).toBe(Number.MAX_SAFE_INTEGER - 2)
})
