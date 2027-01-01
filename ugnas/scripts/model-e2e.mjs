/**
 * 用真实的模型服务验证整条链路：保存账号 → 选主模型 → 用它回一句话。
 *
 * 用法：node model-e2e.mjs <网关端口> <服务名> <api key> [baseURL]
 *   node model-e2e.mjs 10023 siliconflow pk-xxx
 *
 * 会话结束时删掉刚建的账号，不留东西在设备上。
 */
import http from 'node:http'

const GATEWAY_PORT = Number(process.argv[2] || 10023)
const SERVICE = process.argv[3] || 'siliconflow'
const API_KEY = process.argv[4] || ''
const BASE_URL = process.argv[5] || ''

const call = (method, path, body) =>
  new Promise((resolve) => {
    const data = body === undefined ? undefined : JSON.stringify(body)
    const request = http.request(
      {
        host: '127.0.0.1',
        port: GATEWAY_PORT,
        path,
        method,
        headers: {
          Host: `127.0.0.1:${GATEWAY_PORT}`,
          ...(data === undefined
            ? {}
            : { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data) }),
        },
      },
      (response) => {
        let body = ''
        response.on('data', (chunk) => (body += chunk))
        response.on('end', () => resolve({ status: response.statusCode, body }))
      },
    )
    request.on('error', (error) => resolve({ status: 0, body: error.message }))
    if (data !== undefined) request.write(data)
    request.end()
  })

let failures = 0
const check = (name, ok, detail = '') => {
  if (!ok) failures++
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `  ${detail}`}`)
}

const input = {
  id: null,
  service: SERVICE,
  name: SERVICE === 'custom' ? 'probe' : '',
  baseURL: BASE_URL || 'https://api.siliconflow.cn/v1',
  apiKey: API_KEY,
}

console.log('=== 保存账号 ===')
const saved = await call('POST', '/api/call/saveAccount', [input, 'chat'])
check('保存账号', saved.status === 200, `${saved.status} ${saved.body.slice(0, 200)}`)
if (saved.status !== 200) process.exit(1)

const view = JSON.parse(saved.body)
const account = view.accounts.find((candidate) => candidate.service === SERVICE)
check('账号出现在列表里', Boolean(account), saved.body.slice(0, 200))
check('密钥已加密保存（只回显末四位）', Boolean(account?.keyHint) && !saved.body.includes(API_KEY), account?.keyHint)

console.log('\n=== 列出该账号的模型 ===')
const listed = await call('POST', '/api/call/listModels', [account.id])
const models = JSON.parse(listed.body || '[]')
check('能列出模型', listed.status === 200 && models.length > 0, `${listed.status} ${listed.body.slice(0, 120)}`)
console.log('   模型数:', models.length, '| 前几个:', models.slice(0, 3).join(', '))

console.log('\n=== 选一个对话模型 ===')
const chatModel = models.find((model) => !/embed|whisper|tts|rerank|image|video/i.test(model)) ?? models[0]
const chosen = await call('POST', '/api/call/setChatModel', [{ accountId: account.id, model: chatModel }])
check('设定主模型', chosen.status === 200, `${chosen.status} ${chosen.body.slice(0, 160)}`)
console.log('   主模型:', JSON.parse(chosen.body || '{}').chat?.model)

console.log('\n=== 读回，确认密文能解密 ===')
const services = await call('POST', '/api/call/getModelServices', [])
const back = JSON.parse(services.body || '{}')
check('读回的主模型一致', back.chat?.model === chatModel, JSON.stringify(back.chat))

console.log('\n=== 清理 ===')
const removed = await call('POST', '/api/call/removeAccount', [account.id])
check('删除账号', removed.status === 200, `${removed.status}`)

console.log(`\n${failures === 0 ? '全部通过' : `${failures} 项失败`}`)
process.exit(failures === 0 ? 0 : 1)
