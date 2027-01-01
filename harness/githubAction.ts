import type { TaskEvidence } from '../shared/taskEvidence'

export type GitHubTarget = Partial<NonNullable<TaskEvidence['github']>>
type Target = GitHubTarget | undefined
export type GitHubAction = { kind: 'merge' | 'dispatch'; key: string }

export function githubAction(command: string, expected?: Target): GitHubAction | undefined {
  const line = command
    .trim()
    .replace(/(['"])([\w./:=+@\[\]{}-]+)\1/g, '$2')
    .replaceAll('{owner}/{repo}', ':owner/:repo')
  if (!/^gh(?:\.exe)?[ \t]+[\w./:=+\[\]@ \t-]+$/.test(line)) return
  const words = line
    .replace(/\s(-[RrXfF])=?(\S+)/g, ' $1 $2')
    .replace(/\s(--(?:raw-)?field)=/g, ' $1 ')
    .split(/[ \t]+/)
  if (words.includes('--help') || words.includes('-h') || words.includes('--disable-auto')) return
  const isApi = words[1] === 'api'
  const args = words.slice(isApi ? 2 : 1)
  const fields = takeFields(args)
  const method = take(args, '--method', '-X')
  const repo = take(args, '--repo', '-R')
  if (!isApi) {
    const [group, verb, ...options] = args
    if (group === 'pr' && verb === 'merge') {
      const head = take(options, '--match-head-commit')
      if (expected && options.some((word) => /^(?:-R|--repo|--match-head-commit)(?:=|$)/.test(word)))
        throw new Error('合并尚未执行，请只填写一次仓库和目标提交。')
      const target = options.find((word) => !/^--(?:merge|rebase|squash|auto|delete-branch)$/.test(word))
      const url = target && /^https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/pull\/(\d+)$/.exec(target)
      if (url) {
        if (repo) check(expected?.repository?.toLowerCase(), repo.toLowerCase())
        return pull(url[1], url[2], head, expected)
      }
      if (target && /^\d+$/.test(target)) return pull(repo, target, head, expected)
      if (expected) throw new Error('合并尚未执行，请明确填写 PR 编号和 --repo。')
    }
    if (group === 'workflow' && verb === 'run') return dispatch(repo, undefined, options, fields, expected)
    return
  }
  const index = args.findIndex((word) => /^\/?repos\//.test(word))
  if (index < 0) return
  const [resource] = args.splice(index, 1)
  const match =
    /^\/?repos\/([\w.-]+\/[\w.-]+|:owner\/:repo)\/(?:pulls\/(\d+)\/merge|actions\/workflows\/([\w.-]+)\/dispatches)$/.exec(
      resource,
    )
  if (!match) return
  const [, path, number, workflow] = match
  const repository = path === ':owner/:repo' ? undefined : path
  if (number && method === 'PUT') {
    const heads = fields.filter((field) => field.startsWith('sha='))
    if (expected && heads.length > 1) throw new Error('合并尚未执行，请只填写一次目标提交 sha。')
    return pull(repository, number, heads[0]?.slice(4), expected)
  }
  if (workflow && (method === 'POST' || (!method && fields.length)))
    return dispatch(repository, workflow, args, fields, expected)
}

function take(args: string[], long: string, short?: string) {
  const index = args.findIndex((word) => word === short || word === long || word.startsWith(long + '='))
  if (index < 0) return
  if (args[index].startsWith(long + '=')) return args.splice(index, 1)[0].slice(long.length + 1)
  return args.splice(index, 2)[1]
}

function takeFields(args: string[]) {
  const fields: string[] = []
  for (let index = 0; index < args.length; ) {
    if (!/^(-[fF]|--(?:raw-)?field)$/.test(args[index]) || !args[index + 1]) {
      index++
      continue
    }
    const [flag, value] = args.splice(index, 2)
    const isFile = (flag === '-F' || flag === '--field') && value.includes('=@')
    fields.push(isFile ? 'file:' + value : value)
  }
  return fields
}

function pull(
  repository: string | undefined,
  number: string,
  head: string | undefined,
  expected: Target,
): GitHubAction {
  if (expected && !expected.pullNumber) throw new Error('本任务没有授权合并 PR，未执行此操作。')
  checkRepository(expected, repository)
  check(expected?.pullNumber?.toString(), number)
  if (expected?.headSha) {
    if (!head) throw new Error('合并尚未执行。请核对并通过 --match-head-commit 或 API 的 sha 字段指定已批准的提交。')
    const approved = expected.headSha.toLowerCase()
    const supplied = head.toLowerCase()
    if (!/^[a-f0-9]{7,40}$/.test(supplied) || !supplied.startsWith(approved))
      throw new Error('指定的提交与本次任务的 headSha 不一致，未执行合并。请只读核对 PR 的提交。')
  }
  return { kind: 'merge', key: JSON.stringify(['pull', repository?.toLowerCase(), number]) }
}

function dispatch(
  repository: string | undefined,
  apiWorkflow: string | undefined,
  options: string[],
  fields: string[],
  expected: Target,
): GitHubAction | undefined {
  if (expected && !expected.workflow) throw new Error('本任务没有授权触发工作流，未执行此操作。')
  checkRepository(expected, repository)
  let ref = apiWorkflow ? undefined : take(options, '--ref', '-r')
  const workflow = apiWorkflow ?? options.shift()
  if (!workflow || workflow.startsWith('-') || options.length) {
    if (expected) throw new Error('工作流尚未触发，请单独指定工作流文件名，用 -f 逐项填写参数。')
    return
  }
  check(expected?.workflow, workflow)
  const inputs = []
  for (const value of fields) {
    if (apiWorkflow && value.startsWith('ref=')) {
      ref = value.slice(4)
      check(expected?.branch, ref)
    } else inputs.push(apiWorkflow ? value.replace(/^inputs\[([\w-]+)\]=/, '$1=') : value)
  }
  if (expected && !ref) throw new Error('工作流尚未触发，请用 --ref 或 API 的 ref 字段明确指定目标分支。')
  check(expected?.branch, ref)
  return {
    kind: 'dispatch',
    key: JSON.stringify(['dispatch', repository?.toLowerCase(), workflow, ref, inputs.sort()]),
  }
}

function checkRepository(expected: Target, repository: string | undefined) {
  if (expected && !repository) throw new Error('GitHub 操作尚未执行，请用 --repo 明确指定本次任务的仓库。')
  check(expected?.repository?.toLowerCase(), repository?.toLowerCase())
}

function check(expected: string | undefined, actual: string | undefined) {
  if (expected && actual && expected !== actual)
    throw new Error('GitHub 操作目标与本次任务不一致，已阻止执行。请只读核对任务要求。')
}
