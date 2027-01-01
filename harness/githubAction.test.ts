// @vitest-environment node
import { expect, it } from 'vitest'
import { githubAction } from './githubAction'

const merge = 'gh pr merge 1697 --repo org/project --merge'
const workflow = 'gh workflow run release.yml -R org/project --ref main -f version=1.3.4'

it('identifies a single PR across equivalent direct merge commands', () => {
  const action = githubAction(merge)
  expect(action).toBeDefined()
  expect(githubAction('gh pr merge 1697 --merge -R ORG/Project')).toEqual(action)
  expect(githubAction('gh api -X PUT repos/org/project/pulls/1697/merge')).toEqual(action)
})

it('binds a workflow dispatch to its repository, workflow, ref and inputs', () => {
  const action = githubAction(workflow)
  expect(action).toBeDefined()
  expect(githubAction('gh workflow run release.yml -f version=1.3.4 --repo org/project -r main')).toEqual(action)
  expect(
    githubAction(
      'gh api repos/org/project/actions/workflows/release.yml/dispatches -X POST -f ref=main -f inputs[version]=1.3.4',
    ),
  ).toEqual(action)
  for (const item of ['main', 'org/project', 'release.yml', '1.3.4']) {
    expect(githubAction(workflow.replace(item, 'different'))).not.toEqual(action)
  }
})

it.each(['--raw-field=', '--field=', '-F ', '-f ', '-f=', '-F='])(
  'recognizes equivalent literal inputs passed with %s',
  (flag) => {
    const line = workflow.replace('-f ', flag)
    expect(githubAction(line)).toEqual(githubAction(workflow))
    expect(githubAction(line.replace('1.3.4', '1.3.5'))).not.toEqual(githubAction(workflow))
  },
)

const target = { repository: 'org/project', pullNumber: 1697, workflow: 'release.yml', branch: 'main' }
const mergeOnly = { repository: target.repository, pullNumber: target.pullNumber, headSha: '809a1ceb' }
const dispatchOnly = { repository: target.repository, workflow: target.workflow, branch: target.branch }
const head = mergeOnly.headSha.repeat(5)

it.each([
  'gh pr merge --merge --match-head-commit ' + head + ' 1697 -R org/project',
  'gh pr merge 1697 --match-head-commit=' + head + ' --repo=ORG/PROJECT',
  'gh pr merge 1697 -Rorg/project --match-head-commit ' + head,
  'gh pr merge https://github.com/org/project/pull/1697 --merge --match-head-commit ' + head,
  'gh api -XPUT repos/org/project/pulls/1697/merge -f sha=' + head,
  'gh api --method=PUT -f sha=' + head + ' /repos/org/project/pulls/1697/merge',
])('keeps one operation identity for the authorized merge %s', (command) => {
  expect(githubAction(command, mergeOnly)).toEqual(githubAction(merge))
})

it.each([
  'gh workflow run release.yml -Rorg/project -rmain -F version=1.3.4',
  'gh workflow run --repo=org/project --ref=main --raw-field=version=1.3.4 release.yml',
  'gh api -XPOST repos/org/project/actions/workflows/release.yml/dispatches -f ref=main -f inputs[version]=1.3.4',
])('keeps one operation identity for the authorized workflow dispatch %s', (command) => {
  expect(githubAction(command, dispatchOnly)).toEqual(githubAction(workflow))
})

it.each([
  ['gh pr merge 1697 --merge', '--repo'],
  ['gh pr merge --merge --repo org/project', 'PR'],
  ['gh workflow run release.yml --ref main', '--repo'],
  ['gh workflow run release.yml --repo org/project', '--ref'],
  ['gh api -XPOST repos/org/project/actions/workflows/release.yml/dispatches -f inputs[version]=1.3.4', 'ref'],
])('asks for the missing target before running %s', (command, message) => {
  expect(() => githubAction(command, target)).toThrow(message)
})

it.each([
  'gh pr merge 1697 --repo org/project --merge',
  'gh pr merge https://github.com/org/project/pull/1697 --merge',
  'gh api -XPUT repos/org/project/pulls/1697/merge',
  'gh pr merge 1697 -R org/project --match-head-commit deadbeef',
  'gh pr merge --match-head-commit=deadbeef 1697 --repo=org/project',
  'gh api -XPUT repos/org/project/pulls/1697/merge -f sha=deadbeef',
  'gh api --method=PUT -F sha=deadbeef repos/org/project/pulls/1697/merge',
])('rejects a missing or wrong approved source commit before running %s', (command) => {
  expect(() => githubAction(command, mergeOnly)).toThrow()
})

it.each([
  'gh pr merge 1697 -R org/project --repo=org/other',
  'gh pr merge 1697 -R org/project --match-head-commit=809a1ceb --match-head-commit=deadbeef',
  'gh api -XPUT repos/org/project/pulls/1697/merge -f sha=809a1ceb -f sha=deadbeef',
  'gh api -XPUT repos/{owner}/{repo}/pulls/1697/merge',
  'gh api -XPOST --input dispatch.json repos/org/project/actions/workflows/release.yml/dispatches',
])('does not infer a target from conflicting or implicit arguments in %s', (command) => {
  expect(() => githubAction(command, { ...target, headSha: mergeOnly.headSha })).toThrow()
})

it.each([
  [mergeOnly, workflow],
  [mergeOnly, 'gh api -XPOST repos/org/project/actions/workflows/release.yml/dispatches -f ref=main'],
  [dispatchOnly, merge],
  [dispatchOnly, 'gh api -XPUT repos/org/project/pulls/1697/merge'],
] as const)('does not extend a narrow authorization %j to another kind of operation', (expected, command) => {
  expect(() => githubAction(command, expected)).toThrow()
})

it.each([
  'gh api -XGET repos/org/project/pulls/1697/merge',
  'gh api repos/org/other/actions/runs/521',
  'gh workflow view release.yml -R org/other',
])('still allows a separate read %s in a merge-only task', (command) => {
  expect(githubAction(command, mergeOnly)).toBeUndefined()
})

it('keeps ordinary unbound tasks free to use their own command defaults', () => {
  expect(githubAction('gh pr merge 1697')).toBeDefined()
  expect(githubAction('gh workflow run release.yml')).toBeDefined()
})

it.each([
  'gh pr merge 1698 -R org/project',
  'gh pr merge --merge 1698 -R org/project',
  'gh pr merge 1697 --repo=org/another',
  'gh api -X PUT repos/org/project/pulls/123/merge',
  'gh workflow run release.yml -R org/project --ref dev',
  'gh workflow run --ref dev release.yml -R org/project',
  'gh workflow run another.yml -R org/project --ref main',
  'gh api repos/org/project/actions/workflows/release.yml/dispatches -X POST --raw-field=ref=dev',
  'gh api repos/org/another/actions/workflows/release.yml/dispatches -X POST -f ref=main',
])('blocks %s before a command can mutate a different GitHub target', (command) => {
  expect(() => githubAction(command, target)).toThrow()
})

it('does not limit reads and allows both authorized GitHub actions', () => {
  expect(githubAction(merge, target)).toEqual(githubAction(merge))
  expect(githubAction(workflow, target)).toEqual(githubAction(workflow))
  expect(githubAction('gh api repos/org/another/pulls/123', target)).toBeUndefined()
})

it.each([
  'gh pr view 1697',
  'gh pr merge 1697 --help',
  'gh pr merge 1697 --disable-auto',
  'gh api repos/org/project/pulls/1697',
  'gh run view 521',
  'gh workflow view release.yml',
  'echo gh workflow run release.yml',
  'git status',
])('does not limit repeat calls to %s', (command) => {
  expect(githubAction(command)).toBeUndefined()
})
