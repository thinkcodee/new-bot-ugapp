/**
 * UGOS 应用与 NAS 后端之间的约定。
 *
 * 上游 NewBot 1.0.5 把浏览器直连换成了手机 App 专用协议（WebSocket 帧），
 * 配对相关的常量随之删去。UGOS 原生窗口不走那条路 —— 它连的是 NAS 上自己的
 * 后端，走的仍是这里的 REST + SSE 约定，所以这些常量在 UGOS 一侧保留。
 */

/** JSON 没有字节：附件的 Uint8Array 在调用参数里以 { [BYTES_KEY]: base64 } 传。 */
export const BYTES_KEY = '$bytes'

export const REMOTE_API = {
  events: '/api/events', // GET: server-sent HarnessEvents
  call: '/api/call/', // POST /api/call/<bridge method> with the arguments as a JSON array
  attachment: '/api/attachment/', // GET /api/attachment/<library path>: an image
  miniApp: '/api/app/', // GET /api/app/<botId>/<miniAppId>/<version>: a mini app's page
  library: '/api/library/', // GET /api/library/<library path>: a document or a picture to look at
} as const
