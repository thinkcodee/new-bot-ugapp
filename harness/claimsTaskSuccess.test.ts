import { expect, it } from 'vitest'
import { claimsTaskSuccess } from './claimsTaskSuccess'

it.each([
  '执行完成。',
  '已完成。',
  '我已成功执行本次操作。',
  'The operation succeeded.',
  '代码已推送。',
  '推送成功。',
  '构建通过。',
  '构建成功。',
  'The build passed.',
  'I pushed the changes.',
  'The file was written to report.md.',
  'PR #1697 已合并，release.yml 也已触发。',
  'There were errors. The PR has been merged.',
])('recognizes a claim of successful external work (%s)', (text) => {
  expect(claimsTaskSuccess(text)).toBe(true)
})

it.each([
  '尚未完成。',
  '执行失败。',
  '已完成分析，工具调用失败。',
  '已完成总结。',
  '数据分析已完成。',
  '已完成数据分析。',
  '此次执行未成功。',
  '构建没有通过。',
  '构建通过后再推送。',
  'The build has not passed.',
  'The changes were not pushed.',
  '系统未能确认是否执行完成。',
  '我还不能说“已完成。”',
  '不能判断是否已合并，工具报错了。',
  '未核实 PR 是否已合并。',
  'The changes have not been merged.',
  'It is unclear whether the operation succeeded.',
  'The analysis is completed.',
  'The command failed and the file was not written.',
  'I cannot confirm that the file was written.',
  '```text\n已完成\n```',
])('does not promote an explanation, an analysis or an unconfirmed outcome to success (%s)', (text) => {
  expect(claimsTaskSuccess(text)).toBe(false)
})
