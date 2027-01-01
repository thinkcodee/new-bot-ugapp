// @vitest-environment node
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { afterEach, expect, it, vi } from 'vitest'
import { DEFAULT_LIMITS } from '../shared/limits'
import type { TaskEvidence } from '../shared/taskEvidence'
import * as command from './command'
import type { CodingAgentName } from './codingAgents'
import type { SearchConfig } from './webSearch'
import { workTools } from './workTools'
import { createWorkspace } from './workspace'

afterEach(() => {
  vi.unstubAllGlobals()
  vi.restoreAllMocks()
})

const CLAUDE = { id: 'claude', name: 'Claude Code', canSetEffort: true }
const CODEX = { id: 'codex', name: 'Codex', canSetEffort: true }
// Both cmd and POSIX shells short-circuit after a successful echo so no real agent runs.
const FAKE_CODEX = 'echo ran || codex exec -'

function runCommand(codingAgents: CodingAgentName[], github?: TaskEvidence['github']) {
  const workspace = createWorkspace(fs.mkdtempSync(path.join(os.tmpdir(), 'work-tools-')))
  const tools = workTools({
    workspace,
    searchConfig: () => null,
    limits: DEFAULT_LIMITS,
    onStatus: () => {},
    codingAgents,
    github,
  })
  const execute = tools.run_command.execute
  if (!execute) throw new Error('run_command has no execute')
  return (command: string) => execute({ command }, { toolCallId: 't', messages: [], context: {} })
}

it('rejects incomplete dispatches before launching and prevents an equivalent retry after an uncertain result', async () => {
  const run = vi.spyOn(command, 'runCommand').mockRejectedValue(new Error('timeout'))
  const execute = runCommand([], { repository: 'org/project', workflow: 'release.yml', branch: 'main' })
  await expect(execute('gh workflow run release.yml --ref main')).rejects.toThrow('--repo')
  await expect(execute('gh workflow run release.yml -R org/project')).rejects.toThrow('--ref')
  expect(run).not.toHaveBeenCalled()
  await expect(execute('gh workflow run release.yml -R org/project -r main -f version=1.3.4')).rejects.toThrow(
    'timeout',
  )
  await expect(
    execute(
      'gh api -XPOST repos/org/project/actions/workflows/release.yml/dispatches -f ref=main -f inputs[version]=1.3.4',
    ),
  ).rejects.toThrow('重复')
  expect(run).toHaveBeenCalledOnce()
})

it('executes an authorized merge once across CLI and API forms while allowing verification reads', async () => {
  const run = vi.spyOn(command, 'runCommand').mockResolvedValue('ok')
  const execute = runCommand([], { repository: 'org/project', pullNumber: 1697, headSha: '809a1ceb' })
  await expect(execute('gh pr merge 1697 --repo org/project --match-head-commit=deadbeef')).rejects.toThrow()
  await expect(execute('gh workflow run release.yml --repo org/project --ref main')).rejects.toThrow()
  expect(run).not.toHaveBeenCalled()
  const first = execute('gh pr merge --match-head-commit 809a1ceb 1697 -R org/project --merge')
  await expect(execute('gh api -XPUT repos/org/project/pulls/1697/merge -f sha=809a1ceb')).rejects.toThrow('重复')
  await expect(first).resolves.toBe('ok')
  const read = 'gh api repos/org/project/pulls/1697'
  await execute(read)
  await execute(read)
  expect(run.mock.calls.map(([line]) => line)).toEqual([
    'gh pr merge --match-head-commit 809a1ceb 1697 -R org/project --merge',
    read,
    read,
  ])
})

it('refuses to run an installed coding agent, and tells how to hand it the work instead', async () => {
  await expect(runCommand([CLAUDE, CODEX])(FAKE_CODEX)).rejects.toThrow(
    '把这件活交给 run_coding_agent（agent 填 codex），任务说明要求的模型和思考强度填在它的 model、effort 里',
  )
})

it('runs a command by the name of an agent that is not installed here like any other', async () => {
  expect(await runCommand([CLAUDE])(FAKE_CODEX)).toContain('ran')
})

it('reads the selected web search service on each call and makes no request while off', async () => {
  const request = vi.fn<typeof fetch>().mockImplementation(async () => Response.json({ results: [] }))
  vi.stubGlobal('fetch', request)
  let config: SearchConfig | null = null
  const { execute } = workTools({
    workspace: createWorkspace(fs.mkdtempSync(path.join(os.tmpdir(), 'work-tools-'))),
    searchConfig: () => config,
    limits: DEFAULT_LIMITS,
    onStatus: () => {},
    codingAgents: [],
  }).web_search
  if (!execute) throw new Error('web_search has no execute')
  const search = () => execute({ query: 'web' }, { toolCallId: 't', messages: [], context: {} })
  await expect(search()).rejects.toThrow('网络搜索已关闭')
  expect(request).not.toHaveBeenCalled()

  config = { kind: 'deepseek', apiKey: 'sk-test' }
  await search()
  config = { kind: 'tavily', apiKey: 'tvly-test', endpoint: 'https://example.com/web' }
  await search()
  expect(request.mock.calls.map(([url]) => url)).toEqual(['https://api.deepseek.com/v1/tools/search', config.endpoint])
})
