import { z } from 'zod'
import { BYTES_KEY, UNDEFINED_KEY } from '../../shared/ugnasProtocol'
import { strings } from '../../shared/strings'

/**
 * UGOS 前端与 NAS 后端之间传输用的几个小工具。
 *
 * 协议常量在 shared/ugnasProtocol.ts（前后端共用），这里只有浏览器侧的实现。
 */

/** How this device stands with the NAS: connected, cut off for now, or removed there (it has to pair again). */
type Connection = 'online' | 'offline' | 'removed'

export interface ConnectionStore {
  get: () => Connection
  subscribe: (onChange: () => void) => () => void
}

const ErrorBody = z.object({ message: z.string() })
const BASE64_CHUNK = 0x8000 // String.fromCharCode takes its arguments on the stack

/** Why a request failed, in the server's own words where it gave any. */
export async function reasonOf(response: Response): Promise<string> {
  const body = ErrorBody.safeParse(await response.json().catch(() => null))
  return body.success ? body.data.message : strings().remote.noResponse(response.status)
}

/** An attachment's bytes have to travel as text: base64, in a named field. */
function encodeBytes(_key: string, value: unknown) {
  if (!(value instanceof Uint8Array)) return value
  let binary = ''
  for (let start = 0; start < value.length; start += BASE64_CHUNK)
    binary += String.fromCharCode(...value.subarray(start, start + BASE64_CHUNK))
  return { [BYTES_KEY]: btoa(binary) }
}

/**
 * The replacer for a bridge call's argument array: keep optional arguments and bytes distinct from JSON's null.
 * Only gaps in arrays are marked; an object's undefined properties stay omitted as JSON normally does,
 * otherwise a marker could land in a field the handler validates as an optional string.
 */
export function encodeArguments(this: unknown, key: string, value: unknown) {
  if (value === undefined) return Array.isArray(this) ? { [UNDEFINED_KEY]: true } : undefined
  return encodeBytes(key, value)
}
