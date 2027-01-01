import { z } from 'zod'
import { BotId } from './bot'
import { SECTION_NAME_MAX } from './sidebar'
import { TaskStatus } from './bridge'

const Operation = z.string().regex(/^[a-f0-9]{32}$/)
const Sequence = z.int().positive()
const Text = z.string().min(1).max(2000)
const Ref = z.string().min(1).max(100)
export const extraPermissions = ['history', 'core', 'materials', 'amend', 'routines', 'reports', 'web', 'team'] as const
export const isExtra = (name: string) => extraPermissions.some((item) => item === name)
const DocumentId = z.string().min(1).max(256)
export const MAX_MOBILE_PAGE_ITEMS = 200
export const MobilePage = z.strictObject({
  kind: z.literal('page'),
  next: Sequence.nullable(),
  items: z
    .array(
      z.strictObject({
        kind: Ref,
        id: DocumentId,
        title: z.string().max(2000),
        body: z.string().max(120000),
      }),
    )
    .max(MAX_MOBILE_PAGE_ITEMS),
})
export type MobilePage = z.infer<typeof MobilePage>
export const Permissions = z
  .array(z.enum(['read', 'send', 'stopReply', 'stopTask', 'decide', 'handoff', 'execute', ...extraPermissions]))
  .refine((values) => new Set(values).size === values.length && (!values.length || values.includes('read')))
  .refine((values) => !values.includes('execute') || values.includes('send'))
export type Permissions = z.infer<typeof Permissions>
export const ReportWork = z.strictObject({
  files: z.array(DocumentId).max(4),
  flow: DocumentId.optional(),
  search: z.strictObject({ query: z.string().trim().min(1).max(200), destination: DocumentId }).optional(),
})
export const MobileAction = z.discriminatedUnion('kind', [
  z.strictObject({
    kind: z.literal('inspect'),
    botId: BotId,
    section: z.enum([
      'history',
      'core',
      'materials',
      'routines',
      'tasks',
      'questions',
      'source',
      'web',
      'file',
      'app',
      'versions',
      'task',
      'message',
    ]),
    before: Sequence.optional(),
    query: z.string().max(200).optional(),
    id: DocumentId.optional(),
  }),
  z.strictObject({
    kind: z.literal('amend'),
    botId: BotId,
    taskId: Ref,
    revision: z.int().nonnegative(),
    change: Text,
  }),
  z.strictObject({
    kind: z.literal('weekly'),
    botId: BotId,
    taskId: Ref,
    day: z.int().min(0).max(6),
    hour: z.int().min(0).max(23),
    minute: z.int().min(0).max(59),
    version: DocumentId.optional(),
  }),
  z.strictObject({ kind: z.literal('toggle'), botId: BotId, id: DocumentId, enabled: z.boolean() }),
  z.strictObject({
    kind: z.literal('handoff'),
    botId: BotId,
    operation: Operation,
    text: Text,
    origin: BotId.optional(),
    work: ReportWork.optional(),
  }),
  z.strictObject({ kind: z.literal('lookup'), botId: BotId, operation: Operation }),
  z
    .strictObject({
      kind: z.literal('send'),
      botId: BotId,
      operation: Operation,
      text: Text,
      quote: Sequence.optional(),
      taskQuote: Ref.optional(),
      historical: z.literal(true).optional(),
      useDuty: z.literal(true).optional(),
      desktop: z.literal(true).optional(),
    })
    .refine((request) => !(request.desktop && request.useDuty)),
  z.strictObject({ kind: z.literal('stopReply'), botId: BotId, runId: Ref }),
  z.strictObject({ kind: z.literal('stopTask'), botId: BotId, taskId: Ref }),
  z.strictObject({ kind: z.literal('restore'), botId: BotId, seq: Sequence, at: Sequence }),
  z.strictObject({ kind: z.literal('ignore'), botId: BotId, seq: Sequence, at: Sequence }),
  z.strictObject({
    kind: z.literal('answer'),
    free: z.literal(true).optional(),
    desktop: z.literal(true).optional(),
    botId: BotId,
    operation: Operation,
    seq: Sequence,
    at: Sequence,
    text: Text,
  }),
])
export type MobileAction = z.infer<typeof MobileAction>
export const Accepted = z.strictObject({ kind: z.literal('accepted'), ref: Ref })
const Message = z.strictObject({ seq: Sequence, isUser: z.boolean(), text: Text })
const Progress = z.strictObject({
  id: Ref,
  title: Text,
  status: TaskStatus,
  stopping: z.boolean(),
  step: z.int().nonnegative(),
  result: Text.nullable(),
})
export const Receipt = z.strictObject({ kind: z.literal('receipt'), operation: Operation, task: Progress.nullable() })
export type Submission = Extract<MobileAction, { kind: 'handoff' }>
const Question = z.strictObject({ seq: Sequence, at: Sequence, text: Text, answers: z.array(Text).min(1).max(4) })
export const SharedThread = z.strictObject({
  id: BotId,
  profile: z
    .strictObject({ color: z.string().regex(/^#[0-9a-fA-F]{6}$/), shape: Ref, level: z.int().min(1).max(99) })
    .optional(),
  messages: z
    .array(Message)
    .max(16)
    .refine((items) => items.every((item, index) => !index || item.seq > items[index - 1].seq)),
  tasks: z.array(Progress).max(6),
  questions: z.array(Question).max(6),
  reply: z.strictObject({ id: Ref, text: z.string().max(2000) }).nullable(),
})
export type SharedThread = z.infer<typeof SharedThread>
export const MAX_MOBILE_BOTS = 256
const GroupIds = z.array(BotId).min(1).max(MAX_MOBILE_BOTS)
export const MobileGroup = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal(['pinned', 'other', 'archived', 'hidden']), ids: GroupIds }),
  z.strictObject({ kind: z.literal('section'), name: z.string().max(SECTION_NAME_MAX), ids: GroupIds }),
])
export type MobileGroup = z.infer<typeof MobileGroup>

export interface MobileSession {
  snapshot: (
    grant?: string,
    allowed?: ReadonlySet<string>,
  ) => {
    thread: (botId: string) => SharedThread
    groups?: MobileGroup[]
  }
  act: (grant: string, action: MobileAction) => z.infer<typeof Accepted> | z.infer<typeof Receipt> | MobilePage
}
