/**
 * UGOS 专属的资料库文件响应。
 *
 * 上游 1.0.5 把资料库预览改成 Electron 内的本地打开，移除了 `electron/libraryResponses.ts`
 * 里的 `libraryFileResponse`。UGOS 的手机端窗口仍然通过 `/api/library/<path>` 取文件，
 * 因此这里保留一份只依赖 harness/shared 的实现，避免改动上游文件。
 */
import fs from 'node:fs'
import { libraryFile } from '../../harness/library'
import type { Workspace } from '../../harness/workspace'
import { mediaType } from '../../shared/attachment'
import { strings } from '../../shared/strings'

// a file a bot wrote, opened on a device: shown as it is, nothing in it runs
const LIBRARY_FILE_CSP = "sandbox; default-src 'none'; img-src 'self'; media-src 'self'; style-src 'unsafe-inline'"

const text = (status: number, message: string) =>
  new Response(message, { status, headers: { 'content-type': 'text/plain; charset=utf-8' } })

/** A document or a picture in the library, to look at on a device; other files open only on this computer. */
export async function libraryFileResponse(workspace: Workspace, path: string): Promise<Response> {
  const wanted = decodeURIComponent(path)
  try {
    const { absolute, kind } = libraryFile(workspace, wanted)
    const type = kind === 'doc' ? 'text/plain; charset=utf-8' : mediaType(absolute)
    if (!type) return text(403, strings().remote.desktopOnly)
    return new Response(new Uint8Array(await fs.promises.readFile(absolute)), {
      headers: { 'content-type': type, 'content-security-policy': LIBRARY_FILE_CSP },
    })
  } catch {
    return text(404, strings().main.library.missing)
  }
}
