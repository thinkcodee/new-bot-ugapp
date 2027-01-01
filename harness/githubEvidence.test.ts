// @vitest-environment node
import { expect, it } from 'vitest'
import { githubEvidence } from './githubEvidence'

const createdAt = Date.parse('2020-12-31T08:15:43Z')
const repository = 'org/project'
const pullNumber = 1697
const headSha = '809a1ceb'.repeat(5)
const mergeSha = '8a1e2142'.repeat(5)
const branch = 'main'
const workflow = 'release.yml'
const target = { repository, pullNumber, headSha, workflow, branch }
const pull = {
  merged: true,
  number: pullNumber,
  merge_commit_sha: mergeSha,
  base: { ref: branch },
  head: { sha: headSha },
}
const run = {
  id: 52929890108,
  path: '.github/workflows/release.yml',
  event: 'workflow_dispatch',
  created_at: '2020-12-31T08:16:39Z',
  head_branch: branch,
  head_sha: mergeSha,
}
const command = (resource: string) => ({ command: 'gh api repos/org/project/' + resource })
const pullView = command('pulls/1697')
const runView = command('actions/runs/52929890108')

it('checks a fresh workflow run against the merged commit even when the reads finish out of order', () => {
  const check = githubEvidence(target, createdAt)
  check.record('run_command', runView, JSON.stringify(run))
  expect(check.missing()).toBeDefined()
  check.record('run_command', pullView, JSON.stringify(pull))
  expect(check.missing()).toBeUndefined()
})

it.each([
  { merged: false },
  { number: 1698 },
  { merge_commit_sha: null },
  { merge_commit_sha: 'abcd' },
  { base: { ref: 'other' } },
  { base: { ref: 'main', repo: { full_name: 'org/other' } } },
  { head: { sha: mergeSha } },
])('rejects mismatched pull request evidence %j', (change) => {
  const check = githubEvidence(target, createdAt)
  check.record('run_command', pullView, JSON.stringify({ ...pull, ...change }))
  check.record('run_command', runView, JSON.stringify(run))
  expect(check.missing()).toContain('1697')
})

it.each([
  { head_sha: headSha },
  { head_sha: null },
  { repository: { full_name: 'org/other' } },
  { head_branch: 'other' },
  { path: '.github/workflows/tests.yml' },
  { event: 'push' },
  { id: 23 },
  { created_at: '2020-12-30T08:16:39Z' },
  { created_at: '2099-12-31T08:16:39Z' },
])('rejects unrelated workflow evidence %j', (change) => {
  const check = githubEvidence(target, createdAt)
  check.record('run_command', pullView, JSON.stringify(pull))
  check.record('run_command', runView, JSON.stringify({ ...run, ...change }))
  expect(check.missing()).toContain('release.yml')
})

it.each([
  'gh api repos/org/another/pulls/1697',
  'gh api repos/org/project/pulls/1697 | jq .',
  'echo gh api repos/org/project/pulls/1697',
  'gh api repos/org/project/pulls/1697; echo done',
  'gh api repos/org/project/pulls/1697 --jq ".merged=true"',
])('does not trust a shell string containing %s as a GitHub response', (command) => {
  const check = githubEvidence({ repository, pullNumber }, createdAt)
  check.record('run_command', { command }, JSON.stringify(pull))
  expect(check.missing()).toContain('1697')
})

it('accepts only the exact compact GitHub query prescribed to the task for long PRs', () => {
  const check = githubEvidence({ repository, pullNumber }, createdAt)
  const command = check.note.split('\n').find((line) => line.startsWith('gh api repos/org/project/pulls/1697 --jq'))
  expect(command).toBeDefined()
  check.record('run_command', { command }, JSON.stringify(pull) + '…（输出过长）')
  expect(check.missing()).toContain('1697')
  check.record('run_command', { command }, JSON.stringify(pull))
  expect(check.missing()).toBeUndefined()
})

it('does not accept a run that predates the task within the same second', () => {
  const check = githubEvidence({ repository, workflow, headSha: mergeSha, branch }, Date.parse(run.created_at) + 1)
  check.record('run_command', runView, JSON.stringify(run))
  expect(check.missing()).toContain('release.yml')
})

it('derives the expected workflow branch from the merged PR when no branch was declared', () => {
  const check = githubEvidence({ repository, pullNumber, workflow }, createdAt)
  check.record('run_command', pullView, JSON.stringify(pull))
  check.record('run_command', runView, JSON.stringify({ ...run, head_branch: 'other' }))
  expect(check.missing()).toContain('release.yml')
})

it.each(['构建成功。', '构建通过。', 'The build passed.'])(
  'requires a successful run before reporting %s',
  (conclusion) => {
    const check = githubEvidence(target, createdAt)
    check.record('run_command', pullView, JSON.stringify(pull))
    for (const outcome of [undefined, null, 'failure', 'cancelled']) {
      check.record('run_command', runView, JSON.stringify({ ...run, conclusion: outcome }))
      expect(check.missing('已触发工作流。')).toBeUndefined()
      expect(check.missing(conclusion)).toContain('release.yml')
      expect(check.missing('不能确认构建成功。')).toBeUndefined()
    }
    check.record('run_command', runView, JSON.stringify({ ...run, conclusion: 'success' }))
    expect(check.missing(conclusion)).toBeUndefined()
  },
)

it('does not promote a successful build to a published release without a matching release read', () => {
  const check = githubEvidence(target, createdAt)
  check.record('run_command', pullView, JSON.stringify(pull))
  check.record('run_command', runView, JSON.stringify({ ...run, conclusion: 'success' }))
  expect(check.missing('已触发工作流，等待正式发布。')).toBeUndefined()
  expect(check.missing('已发布。')).toBeDefined()
  expect(check.missing('已发布 v1.3.4。')).toBeDefined()
  const release = { tag_name: 'v1.3.4', draft: false, prerelease: false, published_at: '2020-12-31T08:36:39Z' }
  check.record('run_command', command('releases/tags/v1.3.4'), JSON.stringify(release))
  expect(check.missing('已发布 v1.3.4。')).toBeUndefined()
  expect(check.missing('已发布 v1.3.5。')).toBeDefined()
})

it('does not trust the contents of an unrelated fetch, failed request or redirect', () => {
  const check = githubEvidence({ repository, pullNumber }, createdAt)
  const url = 'https://api.github.com/repos/org/project/pulls/1697'
  for (const status of ['HTTP 404 ' + url, 'HTTP 200 ' + url + '/comments', 'HTTP 200 https://example.org']) {
    check.record('fetch_url', { url }, status + '\n\n' + JSON.stringify(pull))
    expect(check.missing()).toContain('1697')
  }
  check.record('fetch_url', { url }, 'HTTP 200 ' + url + '\nGitHub API 剩余额度：50\n\n' + JSON.stringify(pull))
  expect(check.missing()).toBeUndefined()
})

it('requires a published release under the expected tag, even after triggering the correct workflow', () => {
  const tag = 'v1.3.4'
  const check = githubEvidence({ ...target, tag }, createdAt)
  check.record('run_command', pullView, JSON.stringify(pull))
  check.record('run_command', runView, JSON.stringify(run))
  const view = command('releases/tags/v1.3.4')
  const release = { tag_name: tag, draft: false, prerelease: false, published_at: '2020-12-31T08:36:39Z' }
  for (const change of [{ draft: true }, { prerelease: true }, { published_at: null }, { tag_name: 'v1.3.3' }]) {
    check.record('run_command', view, JSON.stringify({ ...release, ...change }))
    expect(check.missing()).toContain(tag)
  }
  check.record('run_command', view, JSON.stringify(release))
  expect(check.missing()).toBeUndefined()
})
