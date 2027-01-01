import { z } from 'zod'
import type { TaskEvidence } from '../shared/taskEvidence'
import { taskStatements } from './claimsTaskSuccess'
import type { GitHubAction } from './githubAction'

const Commit = z.string().regex(/^[a-f0-9]{40}$/)
const Repository = z.object({ full_name: z.string() })
const Pull = z.object({
  number: z.number().int().positive(),
  merged: z.literal(true),
  merge_commit_sha: Commit,
  base: z.object({ ref: z.string(), repo: Repository.optional() }),
  head: z.object({ sha: Commit }),
})
const Run = z.object({
  repository: Repository.optional(),
  event: z.literal('workflow_dispatch'),
  path: z.string(),
  id: z.number().int().positive(),
  created_at: z.iso.datetime(),
  head_branch: z.string(),
  head_sha: Commit,
  conclusion: z.string().nullable().optional(),
})
const Release = z.object({
  tag_name: z.string(),
  draft: z.literal(false),
  prerelease: z.literal(false),
  published_at: z.iso.datetime(),
})

export function githubEvidence(target: NonNullable<TaskEvidence['github']>, startedAt: number) {
  const { repository, pullNumber, workflow, branch, tag } = target
  const expected = target.headSha?.toLowerCase()
  const runs = new Map<number, z.infer<typeof Run>>()
  let merged: { sha: string; ref: string } | undefined
  const publishedTags = new Set<string>()

  function record(name: string, input: unknown, output: unknown) {
    if (typeof output !== 'string') return
    const read = githubRead(name, input, output)
    if (!read || read.repository.toLowerCase() !== repository.toLowerCase()) return
    const { resource, body } = read
    if (pullNumber && resource === 'pulls/' + pullNumber) {
      const pull = Pull.safeParse(body).data
      if (pull?.number !== pullNumber || (branch && pull.base.ref !== branch)) return
      if (pull.base.repo && pull.base.repo.full_name.toLowerCase() !== repository.toLowerCase()) return
      if (!expected || pull.head.sha.startsWith(expected)) merged = { sha: pull.merge_commit_sha, ref: pull.base.ref }
    }
    if (workflow && resource.startsWith('actions/runs/')) {
      const run = Run.safeParse(body).data
      if (!run || resource !== 'actions/runs/' + run.id || run.path !== '.github/workflows/' + workflow) return
      if (run.repository && run.repository.full_name.toLowerCase() !== repository.toLowerCase()) return
      if (branch && run.head_branch !== branch) return
      const created = Date.parse(run.created_at)
      if (created >= startedAt && created <= Date.now()) runs.set(run.id, run)
    }
    if (resource.startsWith('releases/tags/')) {
      const release = Release.safeParse(body).data
      const name = resource.slice('releases/tags/'.length)
      publishedTags.delete(name)
      if (release?.tag_name !== name) return
      const published = Date.parse(release.published_at)
      if (published <= Date.now() && (!workflow || published >= startedAt)) publishedTags.add(name)
    }
  }

  function matchingRuns() {
    return [...runs.values()].filter((run) =>
      merged
        ? run.head_sha === merged.sha && run.head_branch === merged.ref
        : !expected || run.head_sha.startsWith(expected),
    )
  }

  function checkWrite(kind: GitHubAction['kind']) {
    if (kind === 'merge' && merged) throw new Error('已核实 PR 合并，不要再次合并。')
    if (kind !== 'dispatch') return
    if (pullNumber && !merged) throw new Error('先按任务要求只读核对 PR 的合并结果，尚未触发工作流。')
    if (matchingRuns().length) throw new Error('已核实工作流触发，不要再次触发。')
  }

  function missing(conclusion = '') {
    if (pullNumber && !merged) return repository + '#' + pullNumber
    const matching = matchingRuns()
    if (workflow && !matching.length) return repository + ' · ' + workflow
    if (tag && !publishedTags.has(tag)) return repository + ' · ' + tag
    for (const { kind, text } of taskStatements(conclusion, true)) {
      if (kind !== 'success') continue
      if (
        /构建(?:已)?(?:成功|通过)|\bbuild (?:has )?(?:passed|succeeded)\b/iu.test(text) &&
        !matching.some((run) => run.conclusion === 'success')
      )
        return repository + ' · ' + (workflow ?? 'GitHub Actions')
      if (
        /(?:已(?:经)?|成功)(?:正式)?(?:发布|发版)|(?:发布|发版)(?:成功|完成)|\b(?:released|published)\b/iu.test(text)
      ) {
        const version = /\bv?\d+(?:\.\d+){1,3}(?:[-+][\w.-]+)?\b/iu.exec(text)?.[0] ?? tag
        if (!version || !publishedTags.has(version)) return repository + ' · ' + (version ?? 'GitHub Release')
      }
    }
  }

  const resources = [
    pullNumber && 'pulls/' + pullNumber,
    workflow && 'actions/runs/实际运行编号',
    tag && 'releases/tags/' + tag,
  ]
  const note = [
    '每项操作至多尝试一次，不能改参数重试。写操作用单条 gh 命令指定仓库、分支和目标。合并时如指定了 headSha，用 --match-head-commit 或 API 的 sha 指定对应的完整提交。要求先合并再构建时先读回核对合并结果。',
    '在授权范围内，逐条用以下只读命令核实 GitHub 结果（替换实际运行编号，保留原样的字段选择），也可用 fetch_url 读取 https://api.github.com/ 下的对应资源：',
    ...resources.flatMap((resource) =>
      resource ? ['gh api repos/' + repository + '/' + resource + fields(resource)] : [],
    ),
  ].join('\n')
  return { record, missing, note, checkWrite }
}

function fields(resource: string) {
  if (resource.startsWith('pulls/'))
    return ' --jq "{number,merged,merge_commit_sha,base:{ref:.base.ref,repo:{full_name:.base.repo.full_name}},head:{sha:.head.sha}}"'
  if (resource.startsWith('actions/runs/'))
    return ' --jq "{id,event,path,created_at,head_branch,head_sha,conclusion,repository:{full_name:.repository.full_name}}"'
  return ' --jq "{tag_name,draft,prerelease,published_at}"'
}

function githubRead(name: string, input: unknown, output: string) {
  const resource = /^\/?repos\/([\w.-]+\/[\w.-]+)\/(pulls\/\d+|actions\/runs\/\d+|releases\/tags\/[\w.+-]+)$/
  if (name === 'run_command') {
    const command = z.object({ command: z.string() }).safeParse(input).data?.command.trim()
    if (!command?.startsWith('gh api ')) return
    const path = command.slice('gh api '.length).split(' ', 1)[0]
    const match = resource.exec(path)
    if (!match || (command !== 'gh api ' + path && command !== 'gh api ' + path + fields(match[2]))) return
    return { repository: match[1], resource: match[2], body: readJson(output) }
  }
  if (name === 'fetch_url') {
    const url = z.object({ url: z.string() }).safeParse(input).data?.url
    const api = 'https://api.github.com/'
    if (!url?.startsWith(api) || !output.startsWith('HTTP 200 ' + url + '\n')) return
    const match = resource.exec(url.slice(api.length))
    const offset = output.indexOf('\n\n')
    if (match && offset > 0)
      return { repository: match[1], resource: match[2], body: readJson(output.slice(offset + 2)) }
  }
}

function readJson(text: string): unknown {
  try {
    return JSON.parse(text)
  } catch {
    return undefined
  }
}
