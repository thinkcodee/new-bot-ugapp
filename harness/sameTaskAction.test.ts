import { expect, it } from 'vitest'
import { sameTaskAction, type TaskAction } from './sameTaskAction'

const task = { botId: 'chief', brief: '合并 PR #1697' }
const trigger = { repository: 'org/app', workflow: 'release.yml', branch: 'main' }
const workflow = (change: Partial<typeof trigger> & { pullNumber?: number; headSha?: string; tag?: string } = {}) => ({
  ...task,
  brief: '触发构建',
  evidence: { github: { ...trigger, ...change } },
})

it('keeps different command literals separate while recognizing a repeated PR instruction', () => {
  expect(sameTaskAction(task, { ...task, brief: task.brief + '。' })).toBe(true)
  const command = { ...task, brief: '运行命令 echo 你好' }
  expect(sameTaskAction(command, { ...command, brief: command.brief + '。' })).toBe(false)
})

it('keeps independent actions for different executors, flows, apps and files', () => {
  for (const change of [{ botId: 'other' }, { flowId: 'f1' }, { miniAppId: 'app' }])
    expect(sameTaskAction(task, { ...task, ...change })).toBe(false)
  const file = (path: string): TaskAction => ({ ...task, brief: '生成报告', evidence: { files: [path] } })
  expect(sameTaskAction(file('a.md'), file('b.md'))).toBe(false)
})

it('prevents a reworded workflow dispatch while preserving independent targets', () => {
  expect(sameTaskAction(workflow(), { ...workflow({ repository: 'ORG/app' }), brief: '发起构建' })).toBe(true)
  for (const change of [{ branch: 'other' }, { workflow: 'debug.yml' }, { repository: 'org/other' }])
    expect(sameTaskAction(workflow(), workflow(change))).toBe(false)
  expect(sameTaskAction(workflow({ pullNumber: 1 }), workflow({ pullNumber: 2 }))).toBe(false)
  expect(sameTaskAction(workflow({ tag: '1.0' }), workflow({ tag: '2.0' }))).toBe(false)
})

it('lets two specifically requested models do independent analyses without duplicating an external action', () => {
  const analysis = (model: string) => ({
    botId: 'chief',
    brief: '分析这段文字',
    model: { accountId: 'account', model },
  })
  expect(sameTaskAction(analysis('A'), analysis('B'))).toBe(false)
  expect(sameTaskAction({ ...analysis('A'), ...workflow() }, { ...analysis('B'), ...workflow() })).toBe(true)
})
