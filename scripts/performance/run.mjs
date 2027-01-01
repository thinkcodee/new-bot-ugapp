import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import { createRequire } from 'node:module'
import os from 'node:os'
import path from 'node:path'
import { parseArgs } from 'node:util'
import electron from 'electron'
import { build } from 'vite'
import { assess, compare, profiles } from './budget.ts'

const { values } = parseArgs({
  options: {
    baseline: { type: 'string' },
    all: { type: 'boolean' },
    profile: { type: 'string' },
    shared: { type: 'boolean' },
  },
})
const profile = values.profile ?? 'heavy'
if ((values.all && values.profile) || !Object.hasOwn(profiles, profile))
  throw new Error('Choose --all or --profile ' + Object.keys(profiles).join('|'))

const git = (...args) => execFileSync('git', args, { encoding: 'utf8' }).trim()
const source = {
  commit: git('rev-parse', 'HEAD'),
  dirty: Boolean(git('status', '--porcelain')),
  version: process.env.npm_package_version,
  cpu: os.cpus()[0].model,
  platform: [os.platform(), os.arch(), os.release()].join(' '),
}
const probe = createHash('sha256')
for (const file of ['measure.js', 'seed.ts', 'probe.ts', 'budget.ts'])
  probe.update(fs.readFileSync(path.join('scripts/performance', file)))
source.probeSha256 = probe.digest('hex')
const scratch = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'newbot-perf-'))
const output = path.join('performance-results', new Date().toISOString().replaceAll(':', '-'))
try {
  await build({ logLevel: 'warn', build: { outDir: path.join(scratch, 'renderer'), emptyOutDir: true } })
  const outDir = path.join(scratch, 'electron')
  await build({
    configFile: 'vite.electron.config.ts',
    logLevel: 'warn',
    build: {
      outDir,
      rollupOptions: { input: { probe: 'scripts/performance/probe.ts', seed: 'scripts/performance/seed.ts' } },
    },
  })
  const { seedDatabase } = createRequire(import.meta.url)(path.join(outDir, 'seed.cjs'))
  const hash = createHash('sha256')
  for (const folder of ['renderer', 'electron']) {
    const dir = path.join(scratch, folder)
    for (const file of fs.readdirSync(dir, { recursive: true }).sort()) {
      if (/\.(c?js|css|html)$/.test(file)) hash.update(fs.readFileSync(path.join(dir, file)))
    }
  }
  source.buildSha256 = hash.digest('hex')
  fs.mkdirSync(output, { recursive: true })
  process.stdout.write(`Reports: ${output}\n`)
  for (const name of values.all ? Object.keys(profiles) : [profile]) {
    const home = path.join(scratch, name)
    fs.mkdirSync(path.join(home, 'data'), { recursive: true })
    process.stdout.write(`Measuring ${name} ${JSON.stringify(profiles[name])}\n`)
    seedDatabase(path.join(home, 'data', 'app.db'), profiles[name])
    execFileSync(electron, [`--user-data-dir=${home}/profile`, path.join(outDir, 'probe.cjs')], {
      env: { ...process.env, NEW_BOT_HOME: home, PERF_PROFILE: name },
      timeout: 600_000,
      stdio: 'inherit',
    })
    const report = JSON.parse(fs.readFileSync(path.join(home, 'report.json'), 'utf8'))
    const assessment = assess({ ...report, ...report.samples }, values.shared)
    const { metrics, warnings, violations, blocking } = assessment
    const result = { source, shared: Boolean(values.shared), ...report, ...assessment }
    if (values.baseline !== undefined) {
      const baseline = JSON.parse(fs.readFileSync(path.join(values.baseline, name + '.json'), 'utf8'))
      result.comparison = compare(baseline, result)
      process.stdout.write(`Delta from baseline: ${JSON.stringify(result.comparison.delta)}\n`)
    }
    fs.writeFileSync(path.join(output, name + '.json'), JSON.stringify(result, null, 2) + '\n')
    process.stdout.write(`${name}: ${JSON.stringify(metrics)}\n`)
    if (process.env.GITHUB_STEP_SUMMARY) {
      fs.appendFileSync(
        process.env.GITHUB_STEP_SUMMARY,
        `### Desktop performance · ${name}\n\n` +
          `P95 (ms) · cold ${metrics.cold.toFixed(1)} · hot ${metrics.hot.toFixed(1)} · input ${metrics.input.toFixed(1)} · ${metrics.fps.toFixed(1)} fps\n\n` +
          `Long tasks ${metrics.longTasks} · full reads ${metrics.fullReads} · hot reads ${metrics.hotReads} · invalid pages ${metrics.invalidPages}\n\n` +
          `Missed targets [${warnings}] · crossed limits [${violations}] · blocking [${blocking}]\n\n`,
      )
    }
    if (warnings.length || violations.length) {
      const prefix = process.env.GITHUB_ACTIONS ? '::warning::' : ''
      process.stderr.write(
        `${prefix}${name} missed targets [${warnings}], crossed limits [${violations}]. See docs/performance.md.\n`,
      )
    }
    if (blocking.length) process.exitCode = 1
    fs.rmSync(home, { recursive: true, force: true })
  }
} finally {
  fs.rmSync(scratch, { recursive: true, force: true })
}
