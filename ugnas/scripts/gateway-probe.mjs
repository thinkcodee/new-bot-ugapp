/**
 * UGOS 网关入口的实机自检。
 *
 * 在 NAS 上跑（应用已安装并运行），验证用户实际会走的这条路：
 *   1) 经网关的请求不再要求访问口令；
 *   2) 模型服务能存进去、读得回来、删得掉（凭证加密的整条链路）。
 *
 * 用法（容器里）：
 *   node gateway-probe.mjs [网关端口]
 * 端口默认 10023，也就是 UGOS 给应用分配的 HTTP 入口。
 */
import http from 'node:http'

const GATEWAY_PORT = Number(process.argv[2] || 10023)
const PROBE_PORT = 12090

const call = (method, path, body, headers = {}) =>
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
          ...headers,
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

/** 一个假的 OpenAI 兼容端点：保存模型服务时应用会先来问它有哪些模型。 */
function fakeModelService() {
  const server = http.createServer((request, response) => {
    request.resume()
    response.writeHead(200, { 'content-type': 'application/json' })
    response.end(
      JSON.stringify(
        request.url.endsWith('/models')
          ? { data: [{ id: 'probe-model' }] }
          : { id: 'probe-model', choices: [{ message: { content: 'ok' } }] },
      ),
    )
  })
  return new Promise((resolve) => server.listen(PROBE_PORT, '127.0.0.1', () => resolve(server)))
}

const service = await fakeModelService()
let failures = 0
const check = (name, ok, detail = '') => {
  if (!ok) failures++
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `  ${detail}`}`)
}

try {
  const session = await call('GET', '/api/auth/session')
  const required = JSON.parse(session.body || '{}').required
  check('网关入口不要求访问口令', session.status === 200 && required === false, `${session.status} ${session.body}`)

  const language = await call('POST', '/api/call/getLanguage', [])
  check('网关入口可调用应用接口', language.status === 200, `${language.status} ${language.body.slice(0, 80)}`)

  const saved = await call('POST', '/api/call/saveAccount', [
    {
      id: null,
      service: 'custom',
      name: 'probe',
      baseURL: `http://127.0.0.1:${PROBE_PORT}/v1`,
      apiKey: 'sk-probe-key',
      protocol: 'chat',
    },
    'chat',
  ])
  check('模型服务能保存（凭证加密写入）', saved.status === 200, `${saved.status} ${saved.body.slice(0, 160)}`)

  const services = await call('POST', '/api/call/getModelServices', [])
  const accounts = JSON.parse(services.body || '{}').accounts ?? []
  const probe = accounts.find((account) => account.name === 'probe')
  check('模型服务能读回（密文能解密）', services.status === 200 && Boolean(probe), services.body.slice(0, 160))

  if (probe) {
    const removed = await call('POST', '/api/call/removeAccount', [probe.id])
    check('模型服务能移除', removed.status === 200, `${removed.status}`)
  }
} finally {
  service.close()
}

console.log(`\n${failures === 0 ? '全部通过' : `${failures} 项失败`}`)
process.exit(failures === 0 ? 0 : 1)
