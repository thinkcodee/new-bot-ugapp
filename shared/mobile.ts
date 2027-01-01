import {
  MobileGroup,
  MAX_MOBILE_BOTS,
  MobilePage,
  isExtra,
  Accepted,
  Receipt,
  Permissions,
  SharedThread,
} from './mobileSession'
import { z } from 'zod'
import { BotId, BOT_NAME_MAX } from './bot'

export const MAX_MOBILE_THREADS = 8

const Protocol = z.int().positive().max(65535)
const Code = z.string().regex(/^\d{6}$/)
// Unpadded base64url leaves four zero bits in a 16-byte invitation and two in a 32-byte grant.
const Invitation = z.string().regex(/^[\w-]{21}[AQgw]$/)
const Token = z.string().regex(/^[\w-]{42}[AEIMQUYcgkosw048]$/)
const PhoneName = z
  .string()
  .trim()
  .min(1)
  .max(40)
  .regex(/^[^\p{C}]+$/u)
const PublicBot = z.strictObject({ id: BotId, name: z.string().min(1).max(BOT_NAME_MAX) })
type PublicBot = z.infer<typeof PublicBot>

export const MobileRequest = z.strictObject({
  versions: z
    .array(Protocol)
    .min(1)
    .max(8)
    .refine((values) => new Set(values).size === values.length),
  capability: z.literal('botNames'),
})
export const MobilePair = MobileRequest.extend({
  invite: Invitation,
  tailscaleHost: z.ipv4().optional(),
  phone: PhoneName,
  code: Code,
})
const ProtocolOne = { protocol: z.literal(1), botNames: z.literal(1) }
export const MobileFrame = z.discriminatedUnion('kind', [
  MobilePage,
  Accepted,
  Receipt,
  z
    .strictObject({
      kind: z.literal('session'),
      protocol: z.literal([2, 3, 4, 5, 6, 7]),
      groups: z.array(MobileGroup).max(MAX_MOBILE_BOTS).optional(),
      seq: z.int().nonnegative(),
      grant: z.uuid(),
      recipient: z.string().min(1).max(512).nullable().optional(),
      permissions: Permissions,
      bots: z.array(PublicBot).max(MAX_MOBILE_BOTS),
      threads: z.array(SharedThread).max(MAX_MOBILE_THREADS),
      batch: z.strictObject({ offset: z.int().nonnegative(), total: z.int().min(0).max(MAX_MOBILE_BOTS) }).optional(),
    })
    .refine(({ bots, threads, permissions, protocol, recipient, batch, groups }) => {
      if (protocol >= 5 !== Boolean(batch)) return false
      if (protocol === 6 && !permissions.includes('history')) return false
      if (protocol < 7 && permissions.includes('execute')) return false
      if ((protocol >= 6 && permissions.includes('history') && batch?.offset === 0) !== Boolean(groups)) return false
      if (groups) {
        const listed = groups.flatMap((group) => group.ids)
        const ids = new Set(listed)
        if (ids.size !== listed.length || ids.size !== batch?.total || bots.some((bot) => !ids.has(bot.id)))
          return false
      }
      if (batch && (batch.offset + bots.length > batch.total || (!bots.length && batch.total !== 0))) return false
      if (batch && !permissions.includes('read')) return false
      if (!permissions.includes('history') && threads.some((thread) => thread.profile)) return false
      if (protocol < 4 && permissions.some(isExtra)) return false
      if (protocol >= 3 !== (recipient !== undefined)) return false
      if (protocol === 2 && permissions.includes('handoff')) return false
      const ids = new Set(bots.map((bot) => bot.id))
      if (ids.size !== bots.length) return false
      if (!permissions.includes('read')) return !threads.length
      return (
        threads.length === ids.size &&
        new Set(threads.map((thread) => thread.id)).size === ids.size &&
        threads.every((thread) => ids.has(thread.id))
      )
    }),
  z.strictObject({ kind: z.literal('grant'), ...ProtocolOne, token: Token }),
  z.strictObject({
    kind: z.literal('bots'),
    ...ProtocolOne,
    seq: z.int().nonnegative(),
    bots: z
      .array(PublicBot)
      .max(MAX_MOBILE_BOTS)
      .refine((bots) => new Set(bots.map((bot) => bot.id)).size === bots.length),
  }),
  z.strictObject({
    kind: z.literal('error'),
    error: z.enum(['upgrade', 'invalid', 'revoked', 'expired', 'denied', 'offline', 'busy']),
  }),
  z.strictObject({ kind: z.literal('removed') }),
])
export type MobileFrame = z.infer<typeof MobileFrame>

export const MobileBotIds = z
  .array(BotId)
  .min(1)
  .max(MAX_MOBILE_BOTS)
  .refine((ids) => new Set(ids).size === ids.length)
export const MobileApproval = z.strictObject({
  code: Code,
  botIds: MobileBotIds,
  permissions: Permissions.refine((values) => !values.includes('execute')).optional(),
})
const Access = z.strictObject({
  id: z.uuid(),
  botIds: MobileBotIds,
  permissions: Permissions.optional(),
  recipient: z
    .string()
    .regex(/^[a-f0-9]{64}$/)
    .optional(),
  digest: z.string().regex(/^[a-f0-9]{64}$/),
})
const RemoteGrant = Access.extend({ host: z.ipv4(), isEnabled: z.boolean() })
export const canSendToModel = (permissions: Permissions) =>
  permissions.includes('send') || permissions.includes('handoff')

export const MobileGrant = Access.extend({ phone: PhoneName, remote: RemoteGrant.optional() }).refine(
  ({ remote, botIds, permissions, recipient }) =>
    !remote ||
    (remote.botIds.every((id) => botIds.includes(id)) &&
      (remote.permissions ?? []).every((item) => permissions?.includes(item)) &&
      (!canSendToModel(remote.permissions ?? []) || (recipient !== undefined && remote.recipient === recipient))),
)
export type MobileGrant = z.infer<typeof MobileGrant>
export interface MobileView {
  tailscale?: { phoneId: string; host: string; pin: string }
  isOn: boolean
  invitation: string | null
  expiresAt?: number
  isInterrupted?: boolean
  pending: {
    id: string
    phone: string
    canChoose?: boolean
    canHandoff?: boolean
    canWork?: boolean
    canBatch?: boolean
    recipient?: string | null
  } | null
  phones: {
    id: string
    phone: string
    botIds: string[]
    permissions?: Permissions
    isOnline: boolean
    remote?: {
      id: string
      isEnabled: boolean
      isAvailable: boolean
      isOnline: boolean
      botIds: string[]
      permissions?: Permissions
    }
  }[]
  bots: PublicBot[]
}
export interface MobileBridge {
  read: () => Promise<MobileView>
  setEnabled: (isOn: boolean) => Promise<void>
  invite: () => Promise<void>
  inviteRemote: (phoneId: string) => Promise<void>
  grantExecution: (id: string, botIds: string[]) => Promise<void>
  grantRemotePermissions: (id: string, permissions: Permissions) => Promise<void>
  setRemoteEnabled: (id: string, isOn: boolean) => Promise<void>
  cancel: () => Promise<void>
  answer: (requestId: string, approval: z.infer<typeof MobileApproval> | null) => Promise<void>
  restrict: (phoneId: string, permissions: Permissions, botIds?: string[]) => Promise<void>
  revoke: (phoneId: string) => Promise<void>
  subscribe: (listener: (view: MobileView) => void) => () => void
}
