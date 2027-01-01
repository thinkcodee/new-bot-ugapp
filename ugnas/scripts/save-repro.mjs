/**
 * 用真实的模型服务复现保存失败：在 NAS 上跑，打印后端返回的完整错误。
 *
 * 用法：node save-repro.mjs <网关端口> <服务名> <api key> [baseURL]
 *   node save-repro.mjs 10023 siliconflow pk-xxx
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

console.log('=== 服务目录 ===')
const services = await call('POST', '/api/call/getModelServices', [])
console.log(services.body.slice(0, 400))

console.log('\n=== 用后端的模型列表接口（不经过界面）===')
const listed = await call('POST', '/api/call/listModels', ['siliconflow'])
console.log('listModels:', listed.status, listed.body.slice(0, 300))

console.log('\n=== 保存账号（走界面同一条路径）===')
const input = {
  id: null,
  service: SERVICE,
  name: SERVICE === 'custom' ? 'probe' : '',
  baseURL: BASE_URL || 'https://api.siliconflow.cn/v1',
  apiKey: API_KEY,
}
const saved = await call('POST', '/api/call/saveAccount', [input, 'chat'])
console.log('saveAccount:', saved.status)
console.log(saved.body.slice(0, 600))

if (saved.status === 200) {
  const after = await call('POST', '/api/call/getModelServices', [])
  console.log('\n=== 保存后 ===')
  console.log(after.body.slice(0, 400))
  const accounts = JSON.parse(after.body || '{}').accounts ?? []
  const probe = accounts.find((account) => account.service === SERVICE)
  if (probe) {
    const removed = await call('POST', '/api/call/removeAccount', [probe.id])
    console.log('\n清理:', removed.status)
  }
}
