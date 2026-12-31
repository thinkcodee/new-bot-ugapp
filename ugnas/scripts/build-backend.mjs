/**
 * 把 NewBot 的后端（electron/handlers.ts + harness + UGOS 入口）打包成单文件 ESM。
 * 通过 alias 将 electron / electron-updater 替换为 UGOS 兼容层，保持上游源码零改动。
 * 使用 Vite 8 内置的 rolldown，无需新增依赖。
 */
import fs from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { rolldown } from 'rolldown'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const abs = (p) => path.join(root, p)

const bundle = await rolldown({
  input: abs('ugnas/backend/main.ts'),
  platform: 'node',
  external: [/^node:/],
  resolve: {
    alias: {
      electron: abs('ugnas/backend/electron-shim.ts'),
      'electron-updater': abs('ugnas/backend/updater-shim.ts'),
    },
  },
  plugins: [
    // 支持 Vite 的 `?raw` 导入（harness/modelCatalog.json?raw）
    {
      name: 'vite-raw',
      async resolveId(source, importer) {
        if (!source.endsWith('?raw')) return null
        const resolved = await this.resolve(source.slice(0, -4), importer, { skipSelf: true })
        return resolved ? `${resolved.id}?raw` : null
      },
      async load(id) {
        if (!id.endsWith('?raw')) return null
        return `export default ${JSON.stringify(await fs.readFile(id.slice(0, -4), 'utf8'))}`
      },
    },
  ],
})

for (const arch of ['amd64', 'arm64']) {
  await bundle.write({
    file: abs(`ugnas/rootfs_${arch}/bin/server.mjs`),
    format: 'esm',
    codeSplitting: false,
  })
  await fs.chmod(abs(`ugnas/rootfs_${arch}/bin/server.mjs`), 0o644)
}

console.log('[ugnas] backend bundled -> ugnas/rootfs_{amd64,arm64}/bin/')
