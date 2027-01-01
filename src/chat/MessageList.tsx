import { motion } from 'motion/react'
import { Fragment, type RefObject, useState } from 'react'
import { imageType } from '../../shared/attachment'
import type { Collaboration } from '../../shared/collaboration'
import { plainText } from '../../shared/plainText'
import { readableReply } from '../../shared/replyChartText'
import { CollaborationCard } from '../CollaborationCard'
import { Icon } from '../ui/Icon'
import { MiniAppCard } from '../miniApp/MiniAppCard'
import { type MessageFocus, useNavigation } from '../NavigationContext'
import { MessagePages } from './MessagePages'
import { TaskResult } from './TaskResult'
import { canControlTask } from '../../shared/bridge'
import { AmendTaskButton } from '../task/AmendTaskButton'
import { timeLabel } from '../timeLabel'
import { amendmentStatus } from '../taskPhase'
import { TaskRow } from '../task/TaskRow'
import { useTasks } from '../TasksContext'
import { ENTER } from '../ui/motion'
import { type MiniApp, miniAppIdsIn } from '../../shared/miniApp'
import type { Message } from './chatMessages'
import { Markdown, StreamingMarkdown } from './Markdown'
import { useMentions } from './MentionContext'
import { MentionText } from './MentionText'
import { MessageActions } from './MessageActions'
import { SelectableRow } from './SelectableRow'
import { SentImages } from './SentImages'
import { type StreamedReplies, useStreamedReply } from './streamedReplies'
import { UnchangedReports } from './UnchangedReports'
import { AskLine } from './AskLine'
import type { Selection, SelectionEvent } from './selection'
import { strings } from '../../shared/strings'

interface Props {
  messages: Message[]
  hasHistory: boolean
  before?: number
  onLoadEarlier?: () => Promise<boolean>
  scrollRef: RefObject<HTMLElement | null>
  snapshot: RefObject<ReadonlyMap<number, number>>
  initialPages?: ReadonlyMap<number, number>
  receipts: Map<number, Collaboration[]>
  botId: string
  focus?: MessageFocus
  onRead: () => void
  streamedReplies: StreamedReplies
  bubbleColor?: string // fills the user's bubbles; without one they are ink
  selection: Selection | null // null: not in selection mode
  onQuote: (seq: number, text: string) => void
  onSelection: (event: SelectionEvent) => void
  onDelete: (seq: number) => void
  onOpenAsk: (seq: number) => void // shows a card or a question opened on the island
  onReopenAsk: (seq: number) => void
}

export function MessageList({
  messages,
  receipts,
  initialPages,
  snapshot,
  hasHistory,
  before,
  onLoadEarlier,
  ...rest
}: Props) {
  const [initial, setInitial] = useState(hasHistory ? { count: messages.length, before } : null)
  if (hasHistory && (!initial || initial.before !== before)) setInitial({ count: messages.length, before })
  const { bots } = useMentions()
  const [openGroups, setOpenGroups] = useState<string[]>([])
  const toggleGroup = (id: string) =>
    setOpenGroups((current) => (current.includes(id) ? current.filter((each) => each !== id) : [...current, id]))
  return (
    <div className="pt-6" data-testid="messages">
      {onLoadEarlier && (
        <button
          type="button"
          onClick={() => void onLoadEarlier()}
          className="mx-auto block rounded-full px-3 py-1.5 text-sm text-muted"
        >
          {strings().chat.view.loadEarlier}
        </button>
      )}
      <MessagePages
        messages={messages}
        isReady={hasHistory}
        scrollRef={rest.scrollRef}
        initialPages={initialPages}
        snapshot={snapshot}
        target={rest.focus?.seq}
      >
        {(message, index, atTail) => {
          const anchor =
            message.kind === 'unchanged' && openGroups.length
              ? message.items.find((item) => item.kind === 'task-result' && openGroups.includes(item.taskId))
              : undefined
          const opened = anchor?.kind === 'task-result' ? anchor.taskId : undefined
          return (
            <Fragment key={opened ? `unchanged:${opened}` : messageKey(message, index)}>
              <MessageItem
                message={message}
                openGroup={opened}
                onToggleGroup={toggleGroup}
                previous={messages[index - 1]}
                animateIn={atTail && initial !== null && index >= initial.count}
                {...rest}
              />
              {message.kind === 'user' &&
                !rest.selection &&
                receipts.get(message.seq)?.map((item) => (
                  <div key={item.id} className="my-1 w-[min(460px,92%)] self-start">
                    <CollaborationCard item={item} botId={rest.botId} bots={bots} />
                  </div>
                ))}
            </Fragment>
          )
        }}
      </MessagePages>
    </div>
  )
}

function messageKey(message: Message, index: number) {
  if ('seq' in message && message.seq !== undefined) return `${message.kind}:${message.seq}`
  if (message.kind === 'unchanged' || message.kind === 'task-result') return `${message.kind}:${message.taskId}`
  return `${message.kind}:${index}`
}

type ItemProps = Omit<
  Props,
  'messages' | 'receipts' | 'initialPages' | 'snapshot' | 'hasHistory' | 'before' | 'onLoadEarlier'
> & {
  message: Message
  previous?: Message
  openGroup?: string
  onToggleGroup: (id: string) => void
  animateIn: boolean
}

function MessageItem(props: ItemProps) {
  const { message, focus, selection, onRead } = props
  if (message.kind !== 'unchanged') return <SingleMessage {...props} message={message} />
  const hasFocus = focus && message.items.some((item) => item.kind === 'bot' && item.seq === focus.seq)
  return (
    <UnchangedReports
      group={message}
      isOpen={props.openGroup !== undefined}
      onToggle={() => props.onToggleGroup(props.openGroup ?? message.taskId)}
      focusNonce={hasFocus ? focus.nonce : undefined}
      isSelecting={selection !== null}
      onRead={onRead}
    >
      <MessagePages messages={message.items} scrollRef={props.scrollRef} target={focus?.seq}>
        {(item, index) => (
          <MessageItem
            {...props}
            key={messageKey(item, index)}
            message={item}
            previous={message.items[index - 1]}
            animateIn={false}
          />
        )}
      </MessagePages>
    </UnchangedReports>
  )
}

function SingleMessage({
  message,
  previous,
  botId,
  focus,
  onRead,
  streamedReplies,
  bubbleColor,
  selection,
  onQuote,
  onSelection,
  onDelete,
  onOpenAsk,
  onReopenAsk,
  animateIn,
}: ItemProps & { message: Exclude<Message, { kind: 'unchanged' }> }) {
  const { bots, miniApps } = useMentions()
  const enter = animateIn ? ENTER : { initial: false as const }
  const row = (seq: number | undefined) => ({
    seq,
    isSelecting: selection !== null,
    isSelected: seq !== undefined && selection !== null && selection.seqs.has(seq),
    focusNonce: seq !== undefined && focus?.seq === seq ? focus.nonce : undefined,
    onFocusScroll: onRead,
    enter,
    onSelection,
  })
  const actions = (seq: number, text: () => string) => ({
    text,
    onQuote: () => onQuote(seq, text()),
    onStartSelection: () => onSelection({ kind: 'start', seq }),
    onDelete: () => onDelete(seq),
  })
  switch (message.kind) {
    case 'note':
      return (
        <motion.div
          {...enter}
          className="my-4 max-w-[min(600px,62%)] self-center text-xs text-muted [&:first-child]:group-first/page:mt-0"
        >
          {message.text}
        </motion.div>
      )
    case 'task-result':
      return (
        <motion.div {...enter} className="mt-4 max-w-[560px] text-sm text-soft [&:first-child]:group-first/page:mt-0">
          <TaskResult key={message.taskId} botId={botId} message={message} />
        </motion.div>
      )
    case 'from-bot':
      return (
        <motion.div {...enter} className="my-3 max-w-[min(600px,62%)] self-end">
          <div className="mb-1 text-right text-xs text-muted">{strings().chat.messages.askedBy(message.from)}</div>
          <div className="rounded-2xl bg-surface px-3.5 py-2.5 break-words whitespace-pre-wrap shadow-ring">
            {message.text}
          </div>
        </motion.div>
      )
    case 'user':
    case 'queued':
      return (
        <SelectableRow
          {...row(message.kind === 'user' ? message.seq : undefined)}
          side="end"
          // the first bubble after a time divider sits flush under it
          isFlush={!previous || previous.kind === 'note'}
          className="my-5 data-flush:mt-0 data-flush:mb-4"
        >
          <div
            data-queued={message.kind === 'queued' || undefined}
            className="group relative flex flex-col items-end gap-1.5 data-queued:opacity-60"
          >
            {message.kind === 'user' && (
              <MessageActions
                {...actions(message.seq, () => message.text)}
                className="absolute top-0 right-full pr-1"
              />
            )}
            {message.kind === 'user' && message.sentBy && (
              <span className="flex items-center gap-1 text-xs text-muted">
                <Icon name="cube" size={13} />
                {strings().chat.messages.sentFrom(message.sentBy)}
              </span>
            )}
            {message.kind === 'user' && message.quote && <QuotedLine text={message.quote.text} />}
            {message.kind === 'user' && message.attachments && <SentAttachments paths={message.attachments} />}
            {message.text && (
              <div
                style={{ background: bubbleColor }}
                data-tinted={bubbleColor !== undefined || undefined}
                data-user-bubble=""
                className="rounded-2xl bg-ink px-3.5 py-2.5 wrap-anywhere whitespace-pre-wrap text-canvas data-tinted:text-white [&_[data-mention]]:font-semibold [&_[data-mention]]:text-inherit!"
              >
                <MentionText
                  text={message.text}
                  bots={bots}
                  highlight={message.kind === 'user' && focus?.seq === message.seq ? focus.query : undefined}
                />
              </div>
            )}
          </div>
        </SelectableRow>
      )
    case 'bot': {
      const { seq } = message
      const linked = miniAppIdsIn(message.text).flatMap((id) => miniApps.filter((app) => app.id === id))
      const hasReport = previous?.kind === 'task-result' && previous.isRoutine !== false && linked.length > 0
      const highlight = seq !== undefined && focus?.seq === seq ? focus.query : undefined
      return (
        <SelectableRow {...row(seq)} side="start">
          <div className="group relative w-fit max-w-full">
            <Markdown
              key={seq}
              text={message.text}
              highlight={highlight}
              onExpandTable={hasReport ? onRead : undefined}
            />
            {seq !== undefined && (
              <MessageActions
                {...actions(seq, () => readableReply(message.text))}
                model={message.model}
                fallbackFrom={message.fallbackFrom}
                at={message.at}
                requestId={message.requestId}
                className="absolute top-0 left-full pl-1"
              />
            )}
          </div>
          {message.fallbackFrom && (
            <p className="mt-1 ml-1.5 text-xs text-muted">
              <span className="font-mono">{message.fallbackFrom}</span>
              {strings().chat.messages.fellBack}
            </p>
          )}
          {!hasReport && message.at !== undefined && <LinkedMiniApps linked={linked} at={message.at} />}
        </SelectableRow>
      )
    }
    case 'streaming':
      return (
        <SelectableRow {...row(undefined)} side="start">
          <StreamedReply replies={streamedReplies} botId={botId} />
        </SelectableRow>
      )
    case 'task':
      return <StartedTask key={message.taskId} message={message} enter={enter} />
    case 'ask':
      return (
        <motion.div {...enter} className="my-1 max-w-[min(600px,80%)] self-start">
          <AskLine
            ask={message.ask}
            outcome={message.outcome}
            onOpen={() => (message.outcome?.canReopen ? onReopenAsk : onOpenAsk)(message.seq)}
            onReply={selection ? undefined : (text) => onQuote(message.seq, text)}
          />
        </motion.div>
      )
    default:
      return message satisfies never
  }
}

function StartedTask({
  message,
  enter,
}: {
  message: Extract<Message, { kind: 'task' }>
  enter: typeof ENTER | { initial: false }
}) {
  const { taskOf, stop } = useTasks()
  const [isConfirming, setIsConfirming] = useState(false)
  const task = taskOf(message.botId, message.taskId)
  const change = message.confirmation
  const sent = change?.kind === 'amend' ? task?.amendments?.[change.revision] : undefined
  const words = strings().task.amendments
  const { openTask } = useNavigation()
  const { bots } = useMentions()
  const botById = (id: string) => bots.find((candidate) => candidate.id === id)
  const bot = botById(message.botId)
  if (!bot)
    return (
      <motion.div {...enter} className="my-4 self-center text-xs text-muted">
        {message.text}
      </motion.div>
    )
  if (!task)
    return (
      <motion.div {...enter} className="my-2 max-w-[min(420px,80%)] self-start">
        <button
          type="button"
          aria-label={strings().task.open(message.title)}
          onClick={() => openTask({ botId: message.botId, taskId: message.taskId })}
          className="inline-flex max-w-full items-center gap-2 rounded-lg bg-surface px-3 py-2 text-sm text-soft shadow-ring"
        >
          <span className="truncate">{message.text}</span>
          <Icon name="chevron" size={13} />
        </button>
      </motion.div>
    )
  const canStop = canControlTask(task)
  const confirmStop = canStop && (change ? change.kind === 'stop' : isConfirming)
  const requester = task.requestedBy ? (botById(task.requestedBy)?.name ?? task.requestedBy) : bot.name
  return (
    <motion.div {...enter} className="my-2 w-[min(420px,80%)] self-start rounded-xl bg-surface p-1.5 shadow-ring">
      {(change || confirmStop) && (
        <p className="px-2.5 pt-1 text-xs text-muted wrap-anywhere">
          {words.parties(requester, bot.name, timeLabel(task.createdAt))}
        </p>
      )}
      <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center">
        <TaskRow bot={bot} task={task} />
        {canStop && !change && (
          <button
            type="button"
            aria-expanded={isConfirming}
            aria-label={isConfirming ? undefined : strings().task.stop(task.title)}
            onClick={() => setIsConfirming(!isConfirming)}
            className="h-8 shrink-0 rounded-md px-2.5 text-sm text-danger aria-expanded:text-soft"
          >
            {isConfirming ? strings().task.footer.cancel : strings().task.footer.stop}
          </button>
        )}
      </div>
      {confirmStop && (
        <div className="flex items-center justify-between gap-2 border-t border-line px-2.5 pt-2 pb-1">
          <span className="text-sm text-muted">{words.stopHint}</span>
          <button
            type="button"
            onClick={() => {
              setIsConfirming(false)
              stop(message.botId, task.id)
            }}
            className="h-8 shrink-0 rounded-md bg-danger px-3.5 text-sm text-white"
          >
            {words.stop}
          </button>
        </div>
      )}
      {change?.kind === 'amend' && sent && (
        <p role="status" className="px-2.5 pb-1 text-xs text-muted">
          {sent.text === change.text ? amendmentStatus(task, sent.isDelivered) : words.replaced}
        </p>
      )}
      {canStop && change?.kind === 'amend' && (task.amendments?.length ?? 0) === change.revision && (
        <div className="space-y-2 border-t border-line px-2.5 pt-2 pb-1">
          <p className="max-h-36 overflow-y-auto text-md whitespace-pre-wrap wrap-anywhere">{change.text}</p>
          <p className="text-xs text-muted">{words.hint}</p>
          <div className="flex items-center justify-end gap-2">
            <AmendTaskButton
              botId={message.botId}
              taskId={task.id}
              text={change.text}
              revision={change.revision}
              label={words.confirm}
            />
          </div>
        </div>
      )}
    </motion.div>
  )
}

function StreamedReply({ replies, botId }: { replies: StreamedReplies; botId: string }) {
  return <StreamingMarkdown text={useStreamedReply(replies, botId)} />
}

const CARDS_PER_REPLY = 2

/** The mini apps a reply links, each as a card under it. */
function LinkedMiniApps({ linked, at }: { linked: MiniApp[]; at: number }) {
  const { thumbUrl } = useMentions()
  const { openMiniApp } = useNavigation()
  return linked
    .slice(0, CARDS_PER_REPLY)
    .map((app) => (
      <MiniAppCard
        key={app.id}
        app={app}
        at={at}
        thumbUrl={thumbUrl(app)}
        onOpen={(from) => openMiniApp(app.id, from)}
      />
    ))
}

/** What a sent message replies to, in one line above its bubble. */
function QuotedLine({ text }: { text: string }) {
  return (
    <div className="flex max-w-[252px] items-center gap-1 text-sm text-muted">
      <Icon name="reply" size={14} />
      <span className="sr-only">{strings().chat.messages.reply}</span>
      <span className="truncate">{plainText(text)}</span>
    </div>
  )
}

function SentAttachments({ paths }: { paths: string[] }) {
  const { attachmentUrl } = useMentions()
  const images = paths
    .filter((path) => imageType(path))
    .map((path) => ({ src: attachmentUrl(path), name: fileName(path) }))
  return (
    <ul aria-label={strings().chat.messages.attachments} className="flex flex-col items-end gap-1.5">
      {images.length > 0 && (
        <li>
          <SentImages images={images} />
        </li>
      )}
      {paths
        .filter((path) => !imageType(path))
        .map((path) => (
          <li
            key={path}
            className="flex max-w-[260px] items-center gap-1.5 rounded-2xl bg-surface px-3.5 py-2.5 text-sm shadow-ring"
          >
            <Icon name="file" size={16} />
            <span className="truncate">{fileName(path)}</span>
          </li>
        ))}
    </ul>
  )
}

export function fileName(path: string) {
  return path.split(/[\\/]/).at(-1) ?? path
}
