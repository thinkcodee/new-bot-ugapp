import { z } from 'zod'

export const profiles = {
  light: { bots: 5, entries: 1_000 },
  heavy: { bots: 30, entries: 30_000 },
  pro: { bots: 100, entries: 300_000 },
  extreme: { bots: 200, entries: 1_000_000 },
}

export const sampleCount = 20
const timings = z.array(z.number().positive()).min(sampleCount)
const count = z.int().nonnegative()
const Measurements = z.object({
  cold: timings,
  hot: timings,
  input: timings,
  fps: z.number().positive(),
  longTasks: count,
  fullReads: count,
  hotReads: count,
  invalidPages: count,
})

export function assess(values: z.infer<typeof Measurements>, shared = false) {
  const { cold, hot, input, ...other } = Measurements.parse(values)
  const metrics = { cold: p95(cold), hot: p95(hot), input: p95(input), ...other }
  type Metric = keyof typeof metrics
  const warnings: Metric[] = []
  const violations: Metric[] = []
  function check(metric: Metric, target: number, limit: number, lowerIsBetter = true) {
    const misses = (value: number) => (lowerIsBetter ? metrics[metric] > value : metrics[metric] < value)
    if (misses(limit)) violations.push(metric)
    else if (misses(target)) warnings.push(metric)
  }
  check('cold', 80, 150)
  check('hot', 30, 80)
  check('input', 30, 80)
  check('fps', 60, 45, false)
  check('longTasks', 0, Infinity)
  check('fullReads', 0, 0)
  check('hotReads', 0, 0)
  check('invalidPages', 0, 0)
  const blocking = violations.filter((key) => !shared || !['cold', 'hot', 'input', 'fps'].includes(key))
  return { metrics, warnings, violations, blocking }
}

function p95(samples: number[]) {
  return samples.toSorted((left, right) => left - right)[Math.ceil(samples.length * 0.95) - 1]
}

const TimingReport = z.object({
  source: z.object({
    cpu: z.string(),
    platform: z.string(),
    commit: z.string(),
    buildSha256: z.string(),
    probeSha256: z.string(),
  }),
  profile: z.string(),
  workload: z.object({ bots: z.int().positive(), entries: z.int().positive() }),
  electron: z.string(),
  shared: z.boolean(),
  metrics: z.object({
    cold: z.number().positive(),
    hot: z.number().positive(),
    input: z.number().positive(),
    fps: z.number().positive(),
  }),
})

export function compare(baseline: unknown, candidate: unknown) {
  const before = TimingReport.parse(baseline)
  const after = TimingReport.parse(candidate)
  if (
    before.source.cpu !== after.source.cpu ||
    before.source.platform !== after.source.platform ||
    before.source.probeSha256 !== after.source.probeSha256 ||
    before.profile !== after.profile ||
    before.workload.bots !== after.workload.bots ||
    before.workload.entries !== after.workload.entries ||
    before.electron !== after.electron ||
    before.shared !== after.shared
  )
    throw new Error('Baseline mismatch. Rerun both builds with the same machine, Electron, probe and workload.')
  const delta = {
    cold: after.metrics.cold - before.metrics.cold,
    hot: after.metrics.hot - before.metrics.hot,
    input: after.metrics.input - before.metrics.input,
    fps: after.metrics.fps - before.metrics.fps,
  }
  return { source: before.source, metrics: before.metrics, delta }
}
