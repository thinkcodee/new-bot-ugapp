// @vitest-environment node
import { expect, it } from 'vitest'
import { assess, compare, profiles } from './budget'

const samples = (ms: number) => Array(20).fill(ms)
const normal = {
  cold: samples(80),
  hot: samples(30),
  input: samples(30),
  fps: 60,
  longTasks: 0,
  fullReads: 0,
  hotReads: 0,
  invalidPages: 0,
}

it('keeps all four workloads available for release validation', () => {
  expect(Object.values(profiles)).toEqual([
    { bots: 5, entries: 1000 },
    { bots: 30, entries: 30000 },
    { bots: 100, entries: 300000 },
    { bots: 200, entries: 1000000 },
  ])
})

it('measures the nearest-rank 95th percentile instead of averaging away slow clicks', () => {
  const hot = [251, ...samples(10).slice(2), 81]
  expect(assess({ ...normal, hot })).toMatchObject({ metrics: { hot: 81 }, violations: ['hot'] })
})

it('distinguishes a missed target from a red line and includes the boundary', () => {
  expect(assess(normal)).toMatchObject({ warnings: [], violations: [] })
  expect(
    assess({ ...normal, cold: samples(150), hot: samples(80), input: samples(80), fps: 45, longTasks: 1 }),
  ).toMatchObject({ warnings: ['cold', 'hot', 'input', 'fps', 'longTasks'], violations: [] })
  expect(assess({ ...normal, cold: samples(151), input: samples(81), fps: 44 }).violations).toEqual([
    'cold',
    'input',
    'fps',
  ])
})

it('fails a full-history call or a hot reread even with perfect timing', () => {
  expect(assess({ ...normal, fullReads: 1, hotReads: 1 }).violations).toEqual(['fullReads', 'hotReads'])
})

it.each([
  { cold: [] },
  { cold: samples(5).slice(1) },
  { cold: [NaN, ...samples(5)] },
  { cold: [-1, ...samples(5)] },
  { fps: 0 },
])('rejects missing or invalid measurements before scoring #%#', (invalid) => {
  expect(() => assess({ ...normal, ...invalid })).toThrow()
})

it('keeps structural failures blocking on shared machines even when timings are advisory', () => {
  const regression = { ...normal, hot: samples(140), fullReads: 1, hotReads: 1, invalidPages: 1 }
  expect(assess(regression, true).blocking).toEqual(['fullReads', 'hotReads', 'invalidPages'])
  expect(assess(regression).blocking).toEqual(['hot', 'fullReads', 'hotReads', 'invalidPages'])
})

const report = {
  source: { cpu: 'test CPU', platform: 'test OS', commit: 'base', buildSha256: 'test', probeSha256: 'probe' },
  profile: 'light',
  workload: profiles.light,
  electron: '45',
  shared: false,
  metrics: assess(normal).metrics,
}

it('compares the same workload in milliseconds and frames per second', () => {
  const changed = { ...report, metrics: { ...report.metrics, cold: 86, hot: 26, fps: 55 } }
  expect(compare(report, changed).delta).toEqual({ cold: 6, hot: -4, input: 0, fps: -5 })
})

it.each([
  { workload: profiles.extreme },
  { source: { ...report.source, cpu: 'different CPU' } },
  { shared: true },
  { source: { ...report.source, probeSha256: 'new probe' } },
  { electron: '46' },
  { metrics: {} },
])('rejects an incompatible or incomplete baseline #%#', (difference) => {
  expect(() => compare({ ...report, ...difference }, report)).toThrow()
})
