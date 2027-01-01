#!/usr/bin/env node
/**
 * UGOS Core（JS-SDK）接入的验证脚本。
 *
 * 在 Node 里加载前端打包产物里的 ugosSdk chunk，模拟两种运行环境：
 * 1) UGOS 桌面原生窗口（宿主注入 window.isClient 与 CloudWindow_）→ 应取到第三方令牌；
 * 2) 浏览器直连（无宿主）→ 不应取令牌，也不应误判为原生窗口。
 *
 * 用法：node ugnas/scripts/verify-sdk.mjs
 */
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const ASSETS = path.join(ROOT, 'ugnas', 'rootfs_common', 'www', 'assets')

if (!fs.existsSync(ASSETS)) {
  console.error(`缺少前端产物：${ASSETS}\n请先执行 npx vite build -c vite.ugnas.config.ts`)
  process.exit(1)
}

const sdkFile = fs.readdirSync(ASSETS).find((f) => f.startsWith('ugosSdk-'))
if (!sdkFile) {
  console.error('产物里找不到 ugosSdk chunk')
  process.exit(1)
}

let failures = 0
const check = (name, ok, extra = '') => {
  if (!ok) failures++
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `  ${extra}`}`)
}

/** 装一个假的浏览器/宿主环境 */
function setupWindow({ isClient, cloudWindow }) {
  global.window = {
    ...(isClient === undefined ? {} : { isClient }),
    ...(cloudWindow ? { CloudWindow_: cloudWindow } : {}),
    addEventListener() {},
    removeEventListener() {},
    setTimeout,
    clearTimeout,
    location: { href: 'http://192.168.2.2:12345/', reload() {} },
    navigator: { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)' },
    innerWidth: 390,
  }
  // Node 24 的 globalThis.navigator 是只读的 getter，用 defineProperty 覆盖
  Object.defineProperty(globalThis, 'navigator', { value: global.window.navigator, configurable: true, writable: true })
  global.document = {
    title: '',
    body: { innerText: '' },
    querySelector: () => null,
    createElement: () => ({ style: {} }),
  }
  global.self = global.window
}
// 1) UGOS 桌面原生窗口
const calls = []
setupWindow({
  isClient: true,
  cloudWindow: {
    useCapacity: async (cap, _data, timeout) => {
      calls.push({ cap, timeout })
      return cap === 'getThirdToken' ? { third_token: 'TOKEN_FROM_HOST_123' } : null
    },
  },
})

const sdk = await import(path.join(ASSETS, sdkFile))
if (typeof sdk.ugosThirdToken !== 'function') {
  console.error('产物里没有导出 ugosThirdToken')
  process.exit(1)
}

const token = await sdk.ugosThirdToken()
check('原生窗口取到宿主令牌', token === 'TOKEN_FROM_HOST_123', `got=${token}`)
check(
  '调用了 getThirdToken 能力',
  calls.some((c) => c.cap === 'getThirdToken'),
  JSON.stringify(calls),
)
check(
  '令牌调用带超时（宿主无响应时不会卡死）',
  calls.every((c) => typeof c.timeout === 'number' && c.timeout > 0),
  JSON.stringify(calls),
)

// 2) 浏览器直连：没有宿主标志，不应取令牌
setupWindow({ isClient: false })
const browserToken = await sdk.ugosThirdToken()
check('浏览器直连不取令牌', browserToken === undefined, `got=${browserToken}`)

// 3) 完全没有 isClient 标记时也不应取令牌
setupWindow({})
const plainToken = await sdk.ugosThirdToken()
check('无宿主标记时不取令牌', plainToken === undefined, `got=${plainToken}`)

console.log(`\n${failures === 0 ? '全部通过' : `${failures} 项失败`}`)
process.exit(failures === 0 ? 0 : 1)
